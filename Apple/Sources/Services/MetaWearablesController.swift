#if canImport(MWDATCore) && canImport(MWDATCamera)
import Combine
import Foundation
import MWDATCamera
import MWDATCore
import UIKit

@MainActor
enum MetaWearablesControllerInitializationPolicy {
    static func resolve<Interface>(
        configure: () throws -> Void,
        shared: () -> Interface
    ) -> Result<Interface, Error> {
        do {
            try configure()
        } catch {
            return .failure(error)
        }
        return .success(shared())
    }
}

enum MetaWearablesDiagnosticCode {
    static func stream(_ error: StreamError) -> String {
        switch error {
        case .internalError: "stream_internal_error"
        case .deviceNotFound(_): "stream_device_not_found"
        case .deviceNotConnected(_): "stream_device_not_connected"
        case .timeout: "stream_timeout"
        case .videoStreamingError: "stream_video_error"
        case .audioStreamingError: "stream_audio_error"
        case .permissionDenied: "stream_permission_denied"
        case .hingesClosed: "stream_hinges_closed"
        case .thermalHot: "stream_thermal_hot"
        case .batteryLow: "stream_battery_low"
        case .peakPowerLimit: "stream_peak_power_limit"
        case .photoCaptureFailed: "stream_photo_capture_failed"
        case .localNetworkPermissionDenied: "stream_local_network_permission_denied"
        @unknown default: "stream_unknown_error"
        }
    }

    static func session(_ error: DeviceSessionError) -> String {
        switch error {
        case .noEligibleDevice: "session_no_eligible_device"
        case .sessionAlreadyStopped: "session_already_stopped"
        case .sessionAlreadyExists: "session_already_exists"
        case .sessionIdle: "session_idle"
        case .capabilityAlreadyActive: "session_capability_already_active"
        case .capabilityNotFound: "session_capability_not_found"
        case .unexpectedError(description: _): "session_unexpected_error"
        case .thermalCritical: "session_thermal_critical"
        case .thermalEmergency: "session_thermal_emergency"
        case .peakPowerShutdown: "session_peak_power_shutdown"
        case .batteryCritical: "session_battery_critical"
        case .datAppOnTheGlassesUpdateRequired: "session_glasses_app_update_required"
        case .dwaUnavailable: "session_dwa_unavailable"
        case .insufficientSDKVersion: "session_insufficient_sdk_version"
        case .dwaOutOfStuRange: "session_dwa_out_of_stu_range"
        case .notRegistered: "session_app_not_registered"
        case .deviceNotWorn: "session_device_not_worn"
        @unknown default: "session_unknown_error"
        }
    }

    static func sdk(_ error: Error) -> String? {
        if let error = error as? StreamError { return stream(error) }
        if let error = error as? DeviceSessionError { return session(error) }
        return nil
    }

    static func app(_ error: Error) -> String? {
        guard let error = error as? MetaWearablesError else { return nil }
        return switch error {
        case .appNotRegistered: "app_not_registered"
        case .noConnectedGlasses: "glasses_not_connected"
        case .cameraPermissionRequired: "camera_permission_required"
        case .sessionStartTimeout: "session_start_timeout"
        case .glassesAppUpdateRequired: "session_glasses_app_update_required"
        case .sessionStopTimeout: "session_stop_timeout"
        case .cameraUnavailable: "camera_unavailable"
        case .cameraBusy: "camera_busy"
        case .sdkNotConfigured: "sdk_not_configured"
        }
    }

    static func error(_ error: Error) -> String {
        sdk(error)
            ?? app(error)
            ?? MetaConnectionDiagnosticPolicy.safeErrorCode(
                domain: (error as NSError).domain,
                code: (error as NSError).code
            )
            ?? "unclassified"
    }
}

private enum MetaSessionStartOutcome: Equatable, Sendable {
    case started
    case stopped
    case failed
    case glassesAppUpdateRequired
    case timedOut
}

@MainActor
final class MetaWearablesController: ObservableObject {
    @Published private(set) var registrationState: RegistrationState
    @Published private(set) var isDeviceConnected = false
    @Published private(set) var hasCameraPermission = false
    @Published private(set) var hasCheckedCameraPermission = false
    @Published private(set) var cameraPermissionCheckFailed = false
    @Published private(set) var hasCheckedConnectionStatus = false
    @Published private(set) var isGlassesAppUpdateRequired = false
    @Published private(set) var availabilityStatus = MetaConnectionDiagnosticPolicy.AvailabilityStatus.unknown
    @Published private(set) var isConnectionDiagnosticRunning = false
    @Published private(set) var lastError: String?
    private var lastErrorSource: MetaWearablesDiagnosticErrorSource?
    private(set) var lastConnectionDiagnosticStage = CameraDiagnosticStage.notRun
    private(set) var lastConnectionDiagnosticErrorCode: String?

    private let wearables: (any WearablesInterface)?
    private var selector: AutoDeviceSelector?
    private var registrationTask: Task<Void, Never>?
    private var deviceTask: Task<Void, Never>?
    private var availabilityTask: Task<Void, Never>?
    private var sessionTask: Task<Void, Never>?
    private var sessionErrorTask: Task<Void, Never>?
    private var deviceSession: DeviceSession?
    private var cameraCapability: Camera?
    private var frameToken: (any AnyListenerToken)?
    private var stateToken: (any AnyListenerToken)?
    private var errorToken: (any AnyListenerToken)?
    private var voiceInvocationStream: VoiceInvocationsStream?
    private var voiceInvocationToken: (any AnyListenerToken)?
    private var voiceInvocationErrorToken: (any AnyListenerToken)?
    private var voiceInvocationDeviceIdentifier: DeviceIdentifier?
    private var frameHandler: (@MainActor (Data) -> Void)?
    private var lastFrameTime = Date.distantPast
    private var lastPublishedFrameUptime: TimeInterval?
    private var latestFrame: Data?
    private var diagnosticFrameContinuation: AsyncStream<DiagnosticFrameEvent>.Continuation?
    private var cameraPermissionCheckGeneration: UInt64 = 0
    private var sessionCallbackGeneration = MetaCameraSessionGeneration()

    var onConnectionChange: (@MainActor (Bool) -> Void)?
    var onUnexpectedSessionStop: (@MainActor () -> Void)?
    var onCameraStreamFailure: (@MainActor (String) -> Void)?
    var onVoiceInvocation: (@MainActor () -> Bool)?
    var onVoiceInvocationError: (@MainActor (String) -> Void)?
    var isConversationActive: (@MainActor () -> Bool)?

    private enum DiagnosticFrameEvent {
        case frame(Data)
        case failed
        case frameDecodeFailed
    }


    var lastConnectionDiagnosticStageCode: String { lastConnectionDiagnosticStage.code }

    init() {
        let initialization = MetaWearablesControllerInitializationPolicy.resolve(
            configure: { try Wearables.configure() },
            shared: { Wearables.shared }
        )
        switch initialization {
        case .success(let configuredWearables):
            wearables = configuredWearables
            registrationState = configuredWearables.registrationState
            recordError(nil, source: nil)
        case .failure(let error):
            wearables = nil
            registrationState = .unavailable
            recordError(error.localizedDescription, source: .configuration)
        }
    }

    func startMonitoring() {
        guard let wearables, registrationTask == nil, deviceTask == nil, availabilityTask == nil else { return }
        availabilityStatus = .unknown
        hasCheckedConnectionStatus = false
        registrationTask = Task { [weak self, wearables] in
            for await state in wearables.registrationStateStream() {
                guard !Task.isCancelled else { return }
                self?.updateRegistrationState(state)
            }
        }

        availabilityTask = Task { [weak self, wearables] in
            for await identifiers in wearables.devicesStream() {
                guard !Task.isCancelled else { return }
                self?.updateAvailability(identifiers)
            }
        }

        let selector = AutoDeviceSelector(wearables: wearables)
        self.selector = selector
        updateConnectionState(for: selector.activeDevice)
        deviceTask = Task { [weak self, selector] in
            for await identifier in selector.activeDeviceStream() {
                guard !Task.isCancelled else { return }
                self?.updateConnectionState(for: identifier)
            }
        }
    }

    func startRegistration() async throws {
        guard let wearables else { throw MetaWearablesError.sdkNotConfigured }
        if wearables.registrationState == .registered {
            updateRegistrationState(.registered)
            return
        }
        do {
            try await wearables.startRegistration()
        } catch let error as RegistrationError where error == .alreadyRegistered {
            updateRegistrationState(.registered)
        }
    }

    func startUnregistration() async throws {
        guard let wearables, registrationState == .registered else {
            throw MetaWearablesError.appNotRegistered
        }
        guard isConversationActive?() != true else { throw MetaWearablesError.cameraBusy }
        guard !isConnectionDiagnosticRunning else { throw MetaWearablesError.cameraBusy }
        guard await stopCamera() else {
            throw MetaWearablesError.sessionStopTimeout
        }
        try await wearables.startUnregistration()
    }

    func openGlassesAppUpdate() async throws {
        guard let wearables else { throw MetaWearablesError.sdkNotConfigured }
        try await wearables.openDATGlassesAppUpdate()
    }

    func handleURL(_ url: URL) async throws -> Bool {
        guard MetaURLPolicy.shouldHandle(url) else { return false }
        guard let wearables else { throw MetaWearablesError.sdkNotConfigured }
        let accepted = try await wearables.handleUrl(url)
        if accepted {
            updateRegistrationState(wearables.registrationState)
        }
        return accepted
    }

    func invalidateConnectionDiagnosticResultForPermissionRefresh() {
        guard !isConnectionDiagnosticRunning else { return }
        lastConnectionDiagnosticStage = .notRun
        lastConnectionDiagnosticErrorCode = nil
    }

    func checkCameraPermission() async -> Bool {
        guard let wearables, registrationState == .registered else {
            cameraPermissionCheckGeneration &+= 1
            hasCameraPermission = false
            hasCheckedCameraPermission = false
            cameraPermissionCheckFailed = false
            return false
        }
        cameraPermissionCheckGeneration &+= 1
        let generation = cameraPermissionCheckGeneration
        hasCameraPermission = false
        hasCheckedCameraPermission = false
        cameraPermissionCheckFailed = false
        do {
            let granted = try await wearables.checkPermissionStatus(.camera) == .granted
            guard generation == cameraPermissionCheckGeneration else { return false }
            hasCameraPermission = granted
            hasCheckedCameraPermission = true
        } catch {
            guard generation == cameraPermissionCheckGeneration else { return false }
            hasCameraPermission = false
            hasCheckedCameraPermission = false
            cameraPermissionCheckFailed = true
        }
        return hasCameraPermission
    }

    private func checkCameraPermissionForDiagnostic() async -> MetaConnectionDiagnosticPolicy.Result? {
        guard let wearables, registrationState == .registered else {
            cameraPermissionCheckGeneration &+= 1
            hasCameraPermission = false
            hasCheckedCameraPermission = false
            cameraPermissionCheckFailed = false
            return .appNotRegistered
        }
        cameraPermissionCheckGeneration &+= 1
        let generation = cameraPermissionCheckGeneration
        hasCameraPermission = false
        hasCheckedCameraPermission = false
        cameraPermissionCheckFailed = false
        do {
            let granted = try await wearables.checkPermissionStatus(.camera) == .granted
            guard generation == cameraPermissionCheckGeneration else { return .unavailable }
            hasCameraPermission = granted
            hasCheckedCameraPermission = true
            cameraPermissionCheckFailed = false
            return MetaConnectionDiagnosticPolicy.cameraPermissionResult(
                querySucceeded: true,
                granted: granted
            )
        } catch {
            guard generation == cameraPermissionCheckGeneration else { return .unavailable }
            hasCameraPermission = false
            hasCheckedCameraPermission = false
            cameraPermissionCheckFailed = true
            lastConnectionDiagnosticErrorCode = "camera_permission_query_failed"
            VoicePreviewDiagnostics.write("meta diagnostic stage=camera_permission_check error=camera_permission_query_failed")
            return MetaConnectionDiagnosticPolicy.cameraPermissionResult(
                querySucceeded: false,
                granted: false
            )
        }
    }

    func requestCameraPermission() async throws -> Bool {
        guard let wearables, registrationState == .registered else {
            throw MetaWearablesError.appNotRegistered
        }
        cameraPermissionCheckGeneration &+= 1
        let generation = cameraPermissionCheckGeneration
        hasCameraPermission = false
        hasCheckedCameraPermission = false
        cameraPermissionCheckFailed = false
        let status = try await wearables.requestPermission(.camera)
        guard generation == cameraPermissionCheckGeneration else { return hasCameraPermission }
        hasCameraPermission = status == .granted
        hasCheckedCameraPermission = true
        return hasCameraPermission
    }

    func runConnectionDiagnostic(quality: CameraFrameQuality) async -> MetaConnectionDiagnosticPolicy.Result {
        guard !isConnectionDiagnosticRunning else {
            lastConnectionDiagnosticStage = .busy
            return .cameraBusy
        }
        guard wearables != nil else {
            lastConnectionDiagnosticStage = .sdkInitialization
            return .unavailable
        }
        guard isConversationActive?() != true else {
            lastConnectionDiagnosticStage = .busy
            return .cameraBusy
        }
        guard deviceSession == nil, cameraCapability == nil else {
            lastConnectionDiagnosticStage = .busy
            return .cameraBusy
        }

        lastConnectionDiagnosticErrorCode = nil
        isGlassesAppUpdateRequired = false
        lastConnectionDiagnosticStage = .appRegistration
        if let preflight = MetaConnectionDiagnosticPolicy.preflight(
            registered: registrationState == .registered,
            connectionKnown: hasCheckedConnectionStatus,
            glassesConnected: isDeviceConnected,
            cameraPermissionGranted: nil
        ) {
            lastConnectionDiagnosticStage = diagnosticStage(for: preflight)
            return preflight
        }

        isConnectionDiagnosticRunning = true
        defer {
            diagnosticFrameContinuation = nil
            isConnectionDiagnosticRunning = false
        }

        let (events, continuation) = AsyncStream<DiagnosticFrameEvent>.makeStream(
            bufferingPolicy: .bufferingNewest(1)
        )
        diagnosticFrameContinuation = continuation

        do {
            lastConnectionDiagnosticStage = .cameraPermissionCheck
            if let permissionGate = await checkCameraPermissionForDiagnostic() {
                lastConnectionDiagnosticStage = permissionGate == .cameraPermissionRequired
                    ? .cameraPermissionDenied
                    : .cameraPermissionCheck
                continuation.finish()
                return permissionGate
            }
            lastConnectionDiagnosticStage = .sessionCreate
            try await startCamera(
                quality: quality,
                frameHandler: { frame in
                    guard !frame.isEmpty else { return }
                    continuation.yield(.frame(frame))
                },
                allowDuringDiagnostic: true
            )
            if lastConnectionDiagnosticStage == .streamStart {
                lastConnectionDiagnosticStage = .firstFrame
            }
            let result = await waitForDiagnosticFrame(events)
            continuation.finish()
            if lastConnectionDiagnosticErrorCode == nil, result == .cameraStreamTimeout {
                lastConnectionDiagnosticErrorCode = "stream_timeout_no_frame"
                VoicePreviewDiagnostics.write(
                    "meta diagnostic stage=\(lastConnectionDiagnosticStage.code) error=stream_timeout_no_frame"
                )
            } else if lastConnectionDiagnosticErrorCode == nil, result == .cameraStreamFailed {
                lastConnectionDiagnosticErrorCode = "stream_failed_without_sdk_error"
                VoicePreviewDiagnostics.write(
                    "meta diagnostic stage=\(lastConnectionDiagnosticStage.code) error=stream_failed_without_sdk_error"
                )
            }
            let stageBeforeStop = lastConnectionDiagnosticStage
            lastConnectionDiagnosticStage = .sessionStop
            guard await stopCamera() else {
                lastConnectionDiagnosticErrorCode = "session_stop_timeout"
                VoicePreviewDiagnostics.write("meta diagnostic stage=session_stop error=session_stop_timeout")
                return .cameraStopFailed
            }
            lastConnectionDiagnosticStage = result == .cameraStreamOK ? .complete : stageBeforeStop
            return result
        } catch {
            continuation.finish()
            let isAppUpdateRequired = (error as? DeviceSessionError) == .datAppOnTheGlassesUpdateRequired
            if isAppUpdateRequired {
                isGlassesAppUpdateRequired = true
                lastConnectionDiagnosticStage = .glassesAppUpdateRequired
            }
            let stageBeforeStop = lastConnectionDiagnosticStage
            lastConnectionDiagnosticStage = .sessionStop
            guard await stopCamera() else {
                lastConnectionDiagnosticErrorCode = "session_stop_timeout"
                VoicePreviewDiagnostics.write("meta diagnostic stage=session_stop error=session_stop_timeout")
                return .cameraStopFailed
            }
            lastConnectionDiagnosticStage = stageBeforeStop
            if lastConnectionDiagnosticErrorCode == nil {
                lastConnectionDiagnosticErrorCode = MetaWearablesDiagnosticCode.error(error)
            }
            VoicePreviewDiagnostics.write(
                "meta diagnostic stage=\(stageBeforeStop.code) error=\(lastConnectionDiagnosticErrorCode ?? "unclassified")"
            )
            return diagnosticResult(for: error)
        }
    }

    func startCamera(
        quality: CameraFrameQuality,
        frameHandler: @escaping @MainActor (Data) -> Void
    ) async throws {
        try await startCamera(
            quality: quality,
            frameHandler: frameHandler,
            allowDuringDiagnostic: false
        )
    }

    private func startCamera(
        quality: CameraFrameQuality,
        frameHandler: @escaping @MainActor (Data) -> Void,
        allowDuringDiagnostic: Bool
    ) async throws {
        guard allowDuringDiagnostic || !isConnectionDiagnosticRunning else {
            if isConnectionDiagnosticRunning { lastConnectionDiagnosticStage = .busy }
            throw MetaWearablesError.cameraBusy
        }
        guard let wearables, isDeviceConnected else {
            if isConnectionDiagnosticRunning { lastConnectionDiagnosticStage = .deviceConnection }
            throw MetaWearablesError.noConnectedGlasses
        }
        if allowDuringDiagnostic {
            guard hasCameraPermission else {
                lastConnectionDiagnosticStage = .cameraPermissionDenied
                throw MetaWearablesError.cameraPermissionRequired
            }
        } else {
            guard await checkCameraPermission() else { throw MetaWearablesError.cameraPermissionRequired }
        }
        if allowDuringDiagnostic { lastConnectionDiagnosticStage = .sessionStop }
        guard await stopCamera() else { throw MetaWearablesError.sessionStopTimeout }

        let generation = sessionCallbackGeneration.beginNewSession()
        let selector = self.selector ?? AutoDeviceSelector(wearables: wearables)
        self.selector = selector
        if allowDuringDiagnostic { lastConnectionDiagnosticStage = .sessionCreate }
        let session = try wearables.createSession(deviceSelector: selector)
        deviceSession = session
        let startStates = session.stateStream()
        let startErrors = session.errorStream()
        let lifetimeStates = session.stateStream()
        let lifetimeErrors = session.errorStream()
        sessionTask = Task { [weak self] in
            for await state in lifetimeStates {
                guard !Task.isCancelled, let self,
                      self.sessionCallbackGeneration.isCurrent(generation) else { return }
                if state == .paused,
                   self.isConnectionDiagnosticRunning,
                   self.lastConnectionDiagnosticStage != .sessionStop,
                   self.lastConnectionDiagnosticStage != .complete,
                   self.lastConnectionDiagnosticStage != .notRun {
                    self.lastConnectionDiagnosticStage = .sessionPaused
                }
                if state == .started, self.isConnectionDiagnosticRunning,
                   self.lastConnectionDiagnosticStage == .sessionPaused {
                    self.lastConnectionDiagnosticStage = .streamStart
                }
                if state == .stopped {
                    await self.handleUnexpectedSessionStop(generation: generation)
                    return
                }
            }
        }
        sessionErrorTask = Task { [weak self] in
            for await error in lifetimeErrors {
                guard !Task.isCancelled, let self,
                      self.sessionCallbackGeneration.isCurrent(generation) else { return }
                self.handleUnexpectedSessionError(error, generation: generation)
                return
            }
        }
        if allowDuringDiagnostic { lastConnectionDiagnosticStage = .sessionStart }
        try session.start()
        let sessionStartOutcome = await waitForSessionStart(startStates, errors: startErrors)
        guard sessionStartOutcome == .started else {
            if sessionStartOutcome == .glassesAppUpdateRequired {
                isGlassesAppUpdateRequired = true
                if allowDuringDiagnostic {
                    lastConnectionDiagnosticErrorCode = "session_glasses_app_update_required"
                    lastConnectionDiagnosticStage = .glassesAppUpdateRequired
                }
            }
            await stopCamera()
            if sessionStartOutcome == .glassesAppUpdateRequired {
                throw MetaWearablesError.glassesAppUpdateRequired
            }
            throw MetaWearablesError.sessionStartTimeout
        }
        isGlassesAppUpdateRequired = false

        let configuration = StreamConfiguration(
            videoCodec: .raw,
            resolution: quality.metaResolution,
            frameRate: 2
        )
        if allowDuringDiagnostic { lastConnectionDiagnosticStage = .cameraCapability }
        guard let camera = try session.addCamera(config: configuration) else {
            await stopCamera()
            throw MetaWearablesError.cameraUnavailable
        }
        cameraCapability = camera
        self.frameHandler = frameHandler
        latestFrame = nil
        lastFrameTime = .distantPast
        lastPublishedFrameUptime = nil
        frameToken = camera.stream.videoFramePublisher.listen { [weak self] frame in
            guard let image = frame.makeUIImage(),
                  let jpeg = image.jpegData(compressionQuality: 0.62) else {
                Task { @MainActor [weak self] in
                    guard let self,
                          self.sessionCallbackGeneration.isCurrent(generation),
                          self.isConnectionDiagnosticRunning else { return }
                    self.lastConnectionDiagnosticStage = .frameDecode
                    self.lastConnectionDiagnosticErrorCode = "frame_decode_failed"
                    VoicePreviewDiagnostics.write("meta diagnostic stage=frame_decode error=frame_decode_failed")
                    self.diagnosticFrameContinuation?.yield(.frameDecodeFailed)
                }
                return
            }
            Task { @MainActor [weak self] in
                self?.publishFrame(jpeg, generation: generation)
            }
        }
        stateToken = camera.stream.statePublisher.listen { [weak self] state in
            Task { @MainActor [weak self] in
                guard let self,
                      self.sessionCallbackGeneration.isCurrent(generation) else { return }
                switch state {
                case .streaming:
                    if self.isConnectionDiagnosticRunning,
                       self.lastConnectionDiagnosticStage == .streamStart
                        || self.lastConnectionDiagnosticStage == .sessionPaused
                        || self.lastConnectionDiagnosticStage == .streamPaused {
                        self.lastConnectionDiagnosticStage = .firstFrame
                    }
                case .paused:
                    if self.isConnectionDiagnosticRunning,
                       self.lastConnectionDiagnosticStage != .sessionStop,
                       self.lastConnectionDiagnosticStage != .complete,
                       self.lastConnectionDiagnosticStage != .notRun {
                        self.lastConnectionDiagnosticStage = .streamPaused
                    }
                case .stopped:
                    guard self.isConnectionDiagnosticRunning,
                          self.lastConnectionDiagnosticStage != .sessionStop,
                          self.lastConnectionDiagnosticStage != .complete,
                          self.lastConnectionDiagnosticErrorCode == nil else { return }
                    self.lastConnectionDiagnosticErrorCode = "stream_stopped_without_error"
                    self.lastConnectionDiagnosticStage = .streamFailure
                    VoicePreviewDiagnostics.write(
                        "meta diagnostic stage=stream_failure error=stream_stopped_without_error"
                    )
                    self.diagnosticFrameContinuation?.yield(.failed)
                default:
                    break
                }
            }
        }
        errorToken = camera.stream.errorPublisher.listen { [weak self] error in
            let safeCode = MetaWearablesDiagnosticCode.stream(error)
            Task { @MainActor [weak self] in
                guard let self,
                      self.sessionCallbackGeneration.isCurrent(generation) else { return }
                VoicePreviewDiagnostics.write("meta stream error code=\(safeCode)")
                if self.isConnectionDiagnosticRunning {
                    guard self.lastConnectionDiagnosticStage != .sessionStop,
                          self.lastConnectionDiagnosticStage != .complete else { return }
                    self.lastConnectionDiagnosticErrorCode = safeCode
                    self.lastConnectionDiagnosticStage = .streamFailure
                    VoicePreviewDiagnostics.write(
                        "meta diagnostic stage=stream_failure error=\(safeCode)"
                    )
                    self.diagnosticFrameContinuation?.yield(.failed)
                    return
                }
                self.recordError(error.localizedDescription, source: .cameraStream)
                self.onCameraStreamFailure?(error.localizedDescription)
            }
        }
        if allowDuringDiagnostic { lastConnectionDiagnosticStage = .streamStart }
        camera.stream.start()
    }

    @discardableResult
    func stopCamera() async -> Bool {
        sessionCallbackGeneration.invalidate()
        sessionTask?.cancel()
        sessionTask = nil
        sessionErrorTask?.cancel()
        sessionErrorTask = nil
        frameHandler = nil
        latestFrame = nil
        lastFrameTime = .distantPast
        lastPublishedFrameUptime = nil
        await frameToken?.cancel()
        await stateToken?.cancel()
        await errorToken?.cancel()
        frameToken = nil
        stateToken = nil
        errorToken = nil

        guard let session = deviceSession else {
            cameraCapability = nil
            return true
        }
        cameraCapability?.stop()
        if session.state != .stopped {
            let states = session.stateStream()
            if session.state != .stopping { session.stop() }
            let stopped = await SessionStopPolicy.waitForStop(
                states: states,
                stoppedState: .stopped,
                timeout: .seconds(5)
            )
            guard stopped else {
                recordError(L("meta.session_stop_timeout"), source: .cameraSession)
                return false
            }
        }
        cameraCapability = nil
        deviceSession = nil
        return true
    }

    func photoFrame(maximumAge: TimeInterval = 3) -> Data? {
        let age = Date().timeIntervalSince(lastFrameTime)
        guard age >= 0, age <= maximumAge else { return nil }
        return latestFrame
    }

    private func waitForDiagnosticFrame(
        _ events: AsyncStream<DiagnosticFrameEvent>
    ) async -> MetaConnectionDiagnosticPolicy.Result {
        await withTaskGroup(of: MetaConnectionDiagnosticPolicy.Result.self) { group in
            group.addTask {
                for await event in events {
                    switch event {
                    case .frame(let data) where !data.isEmpty:
                        return .cameraStreamOK
                    case .failed:
                        return .cameraStreamFailed
                    case .frameDecodeFailed:
                        return .cameraStreamFailed
                    case .frame:
                        continue
                    }
                }
                return .cameraStreamFailed
            }
            group.addTask {
                do {
                    try await Task.sleep(for: .seconds(15))
                    return MetaConnectionDiagnosticPolicy.timeoutResult(sleepCompleted: true)
                } catch {
                    return MetaConnectionDiagnosticPolicy.timeoutResult(sleepCompleted: false)
                }
            }
            let result = await group.next() ?? .cameraStreamFailed
            group.cancelAll()
            return result
        }
    }

    private func diagnosticResult(for error: Error) -> MetaConnectionDiagnosticPolicy.Result {
        if let sessionError = error as? DeviceSessionError {
            return sessionError == .datAppOnTheGlassesUpdateRequired
                ? .glassesAppUpdateRequired
                : .cameraStreamFailed
        }
        guard let error = error as? MetaWearablesError else { return .cameraStreamFailed }
        switch error {
        case .appNotRegistered:
            return .appNotRegistered
        case .noConnectedGlasses:
            return .glassesNotConnected
        case .cameraPermissionRequired:
            return .cameraPermissionRequired
        case .sessionStopTimeout:
            return .cameraStopFailed
        case .glassesAppUpdateRequired:
            return .glassesAppUpdateRequired
        case .sdkNotConfigured:
            return .unavailable
        case .cameraBusy:
            return .cameraBusy
        case .sessionStartTimeout, .cameraUnavailable:
            return .cameraStreamFailed
        }
    }

    private func diagnosticStage(for result: MetaConnectionDiagnosticPolicy.Result) -> CameraDiagnosticStage {
        switch result {
        case .unavailable: .unavailable
        case .connectionUnknown, .glassesNotConnected: .deviceConnection
        case .appNotRegistered: .appRegistration
        case .cameraPermissionRequired: .cameraPermissionDenied
        case .glassesAppUpdateRequired: .glassesAppUpdateRequired
        case .cameraStreamOK: .complete
        case .cameraStreamFailed, .cameraStreamTimeout: .firstFrame
        case .cameraStopFailed: .sessionStop
        case .cameraBusy: .busy
        }
    }

    private func waitForSessionStart(
        _ states: AsyncStream<DeviceSessionState>,
        errors: AsyncStream<DeviceSessionError>
    ) async -> MetaSessionStartOutcome {
        await withTaskGroup(of: MetaSessionStartOutcome.self) { group in
            group.addTask {
                for await state in states {
                    if state == .started { return .started }
                    if state == .stopped { return .stopped }
                }
                return .stopped
            }
            group.addTask {
                for await error in errors {
                    return error == .datAppOnTheGlassesUpdateRequired
                        ? .glassesAppUpdateRequired
                        : .failed
                }
                return .failed
            }
            group.addTask {
                try? await Task.sleep(for: .seconds(15))
                return .timedOut
            }
            let outcome = await group.next() ?? .timedOut
            group.cancelAll()
            return outcome
        }
    }

    private func updateRegistrationState(_ state: RegistrationState) {
        registrationState = state
        guard state == .registered else {
            cameraPermissionCheckGeneration &+= 1
            hasCameraPermission = false
            hasCheckedCameraPermission = false
            cameraPermissionCheckFailed = false
            return
        }
    }

    private func updateAvailability(_ identifiers: [DeviceIdentifier]) {
        availabilityStatus = MetaConnectionDiagnosticPolicy.availabilityStatus(deviceCount: identifiers.count)
    }

    private func updateConnectionState(for identifier: DeviceIdentifier?) {
        hasCheckedConnectionStatus = true
        let connected = identifier.flatMap { wearables?.deviceForIdentifier($0)?.linkState == .connected } ?? false
        updateVoiceInvocationStream(for: connected ? identifier : nil)
        guard connected != isDeviceConnected else { return }
        isDeviceConnected = connected
        onConnectionChange?(connected)
    }

    private func updateVoiceInvocationStream(for identifier: DeviceIdentifier?) {
        guard let wearables, let identifier else {
            stopVoiceInvocations()
            return
        }
        guard voiceInvocationDeviceIdentifier != identifier || voiceInvocationStream == nil else { return }
        stopVoiceInvocations()

        do {
            let stream = try VoiceInvocationsStream(wearables: wearables)
            voiceInvocationStream = stream
            voiceInvocationDeviceIdentifier = identifier
            voiceInvocationToken = stream.invocationsPublisher.listen { [weak self] invocation in
                guard let launch = invocation as? LaunchApp else { return }
                Task { @MainActor [weak self] in
                    guard let self else { return }
                    let accepted = self.onVoiceInvocation?() ?? false
                    let delivered: Bool
                    if accepted {
                        delivered = await launch.responseHandle.sendSuccess(actionOutput: nil)
                    } else {
                        delivered = await launch.responseHandle.sendFailure(actionOutput: nil)
                    }
                    if !delivered {
                        self.reportVoiceInvocationError(L("meta.voice_invocation_failed"))
                    }
                }
            }
            voiceInvocationErrorToken = stream.errorPublisher.listen { [weak self] error in
                Task { @MainActor [weak self] in
                    self?.reportVoiceInvocationError(error.localizedDescription)
                }
            }
            try stream.start(deviceIdentifier: identifier)
        } catch {
            stopVoiceInvocations()
            reportVoiceInvocationError(error.localizedDescription)
        }
    }

    private func stopVoiceInvocations() {
        let stream = voiceInvocationStream
        voiceInvocationStream = nil
        voiceInvocationDeviceIdentifier = nil
        stream?.stop()

        let invocationToken = voiceInvocationToken
        let errorToken = voiceInvocationErrorToken
        voiceInvocationToken = nil
        voiceInvocationErrorToken = nil
        Task {
            await invocationToken?.cancel()
            await errorToken?.cancel()
        }
    }

    private func reportVoiceInvocationError(_ message: String) {
        recordError(message, source: .voiceInvocation)
        onVoiceInvocationError?(message)
    }

    private func recordError(
        _ message: String?,
        source: MetaWearablesDiagnosticErrorSource?
    ) {
        lastError = message
        lastErrorSource = message == nil ? nil : source
    }

    private func clearRecoveredCameraError() {
        guard lastErrorSource?.isClearedByCameraFrame == true else { return }
        recordError(nil, source: nil)
    }

    private func publishFrame(_ data: Data, generation: UInt64) {
        let uptime = ProcessInfo.processInfo.systemUptime
        guard sessionCallbackGeneration.isCurrent(generation),
              GeminiLiveFrameRatePolicy.canPublish(lastFrameUptime: lastPublishedFrameUptime, now: uptime) else {
            return
        }
        lastPublishedFrameUptime = uptime
        lastFrameTime = Date()
        latestFrame = data
        if !isConnectionDiagnosticRunning {
            clearRecoveredCameraError()
        }
        frameHandler?(data)
    }

    private func handleUnexpectedSessionStop(generation: UInt64) async {
        guard sessionCallbackGeneration.isCurrent(generation) else { return }
        let cleanupGeneration = sessionCallbackGeneration.invalidate()
        let frameToken = self.frameToken
        let stateToken = self.stateToken
        let errorToken = self.errorToken
        let sessionErrorTask = self.sessionErrorTask
        let isDiagnostic = isConnectionDiagnosticRunning
        if isDiagnostic {
            lastConnectionDiagnosticErrorCode = "session_stopped"
            if lastConnectionDiagnosticStage != .sessionStop,
               lastConnectionDiagnosticStage != .complete {
                lastConnectionDiagnosticStage = .streamFailure
            }
            VoicePreviewDiagnostics.write("meta diagnostic stage=stream_failure error=session_stopped")
            diagnosticFrameContinuation?.yield(.failed)
        }
        await frameToken?.cancel()
        await stateToken?.cancel()
        await errorToken?.cancel()
        guard sessionCallbackGeneration.isCurrent(cleanupGeneration) else { return }
        self.frameToken = nil
        self.stateToken = nil
        self.errorToken = nil
        sessionErrorTask?.cancel()
        self.sessionErrorTask = nil
        cameraCapability = nil
        deviceSession = nil
        sessionTask = nil
        frameHandler = nil
        latestFrame = nil
        if !isDiagnostic { onUnexpectedSessionStop?() }
    }

    private func handleUnexpectedSessionError(_ error: DeviceSessionError, generation: UInt64) {
        guard sessionCallbackGeneration.isCurrent(generation), deviceSession != nil else { return }
        isGlassesAppUpdateRequired = error == .datAppOnTheGlassesUpdateRequired
        let safeCode = MetaWearablesDiagnosticCode.session(error)
        VoicePreviewDiagnostics.write("meta session error code=\(safeCode)")
        if isConnectionDiagnosticRunning {
            guard lastConnectionDiagnosticStage != .sessionStop,
                  lastConnectionDiagnosticStage != .complete else { return }
            lastConnectionDiagnosticErrorCode = safeCode
            if isGlassesAppUpdateRequired {
                lastConnectionDiagnosticStage = .glassesAppUpdateRequired
            }
            if lastConnectionDiagnosticStage == .firstFrame
                || lastConnectionDiagnosticStage == .frameDecode
                || lastConnectionDiagnosticStage == .sessionPaused
                || lastConnectionDiagnosticStage == .streamPaused {
                lastConnectionDiagnosticStage = .streamFailure
            }
            diagnosticFrameContinuation?.yield(.failed)
        } else {
            recordError(error.localizedDescription, source: .cameraSession)
            onCameraStreamFailure?(error.localizedDescription)
        }
        deviceSession?.stop()
    }
}

private enum MetaWearablesError: LocalizedError {
    case appNotRegistered
    case noConnectedGlasses
    case cameraPermissionRequired
    case sessionStartTimeout
    case glassesAppUpdateRequired
    case sessionStopTimeout
    case cameraUnavailable
    case cameraBusy
    case sdkNotConfigured

    var errorDescription: String? {
        switch self {
        case .appNotRegistered:
            return L("meta.registration_required")
        case .noConnectedGlasses:
            return L("meta.glasses_not_connected")
        case .cameraPermissionRequired:
            return L("meta.camera_permission_required")
        case .sessionStartTimeout:
            return L("meta.session_timeout")
        case .glassesAppUpdateRequired:
            return L("settings.meta_app_update_required")
        case .sessionStopTimeout:
            return L("meta.session_stop_timeout")
        case .cameraUnavailable:
            return L("meta.camera_unavailable")
        case .cameraBusy:
            return L("settings.meta_connection_test_busy")
        case .sdkNotConfigured:
            return L("meta.sdk_configuration_failed")
        }
    }
}

private extension CameraFrameQuality {
    var metaResolution: StreamingResolution {
        switch self {
        case .low: return .low
        case .medium: return .medium
        case .high: return .high
        }
    }
}
#endif
