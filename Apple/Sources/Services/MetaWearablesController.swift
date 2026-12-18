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

@MainActor
final class MetaWearablesController: ObservableObject {
    @Published private(set) var registrationState: RegistrationState
    @Published private(set) var isDeviceConnected = false
    @Published private(set) var hasCameraPermission = false
    @Published private(set) var hasCheckedCameraPermission = false
    @Published private(set) var hasCheckedConnectionStatus = false
    @Published private(set) var availabilityStatus = MetaConnectionDiagnosticPolicy.AvailabilityStatus.unknown
    @Published private(set) var isConnectionDiagnosticRunning = false
    @Published private(set) var lastError: String?
    private(set) var lastConnectionDiagnosticStage = CameraDiagnosticStage.notRun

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
    private var latestFrame: Data?
    private var diagnosticFrameContinuation: AsyncStream<DiagnosticFrameEvent>.Continuation?
    private var cameraPermissionCheckGeneration: UInt64 = 0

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
            lastError = nil
        case .failure(let error):
            wearables = nil
            registrationState = .unavailable
            lastError = error.localizedDescription
        }
    }

    func startMonitoring() {
        guard let wearables, registrationTask == nil, deviceTask == nil, availabilityTask == nil, lastError == nil else { return }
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
        try await wearables.startRegistration()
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

    func handleURL(_ url: URL) async throws -> Bool {
        guard MetaURLPolicy.shouldHandle(url) else { return false }
        guard let wearables else { throw MetaWearablesError.sdkNotConfigured }
        let accepted = try await wearables.handleUrl(url)
        if accepted {
            updateRegistrationState(wearables.registrationState)
        }
        return accepted
    }

    func checkCameraPermission() async -> Bool {
        guard let wearables, registrationState == .registered else {
            cameraPermissionCheckGeneration &+= 1
            hasCameraPermission = false
            hasCheckedCameraPermission = false
            return false
        }
        cameraPermissionCheckGeneration &+= 1
        let generation = cameraPermissionCheckGeneration
        hasCameraPermission = false
        hasCheckedCameraPermission = false
        do {
            let granted = try await wearables.checkPermissionStatus(.camera) == .granted
            guard generation == cameraPermissionCheckGeneration else { return false }
            hasCameraPermission = granted
            hasCheckedCameraPermission = true
        } catch {
            guard generation == cameraPermissionCheckGeneration else { return false }
            lastError = error.localizedDescription
            hasCameraPermission = false
            hasCheckedCameraPermission = false
        }
        return hasCameraPermission
    }

    private func checkCameraPermissionForDiagnostic() async -> MetaConnectionDiagnosticPolicy.Result? {
        guard let wearables, registrationState == .registered else {
            cameraPermissionCheckGeneration &+= 1
            hasCameraPermission = false
            hasCheckedCameraPermission = false
            return .appNotRegistered
        }
        cameraPermissionCheckGeneration &+= 1
        let generation = cameraPermissionCheckGeneration
        hasCameraPermission = false
        hasCheckedCameraPermission = false
        do {
            let granted = try await wearables.checkPermissionStatus(.camera) == .granted
            guard generation == cameraPermissionCheckGeneration else { return .unavailable }
            hasCameraPermission = granted
            hasCheckedCameraPermission = true
            return MetaConnectionDiagnosticPolicy.cameraPermissionResult(
                querySucceeded: true,
                granted: granted
            )
        } catch {
            guard generation == cameraPermissionCheckGeneration else { return .unavailable }
            hasCameraPermission = false
            hasCheckedCameraPermission = false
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
            let stageBeforeStop = lastConnectionDiagnosticStage
            lastConnectionDiagnosticStage = .sessionStop
            guard await stopCamera() else { return .cameraStopFailed }
            lastConnectionDiagnosticStage = result == .cameraStreamOK ? .complete : stageBeforeStop
            return result
        } catch {
            continuation.finish()
            let stageBeforeStop = lastConnectionDiagnosticStage
            lastConnectionDiagnosticStage = .sessionStop
            guard await stopCamera() else { return .cameraStopFailed }
            lastConnectionDiagnosticStage = stageBeforeStop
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
                guard !Task.isCancelled else { return }
                if state == .paused,
                   self?.isConnectionDiagnosticRunning == true,
                   self?.lastConnectionDiagnosticStage != .sessionStop,
                   self?.lastConnectionDiagnosticStage != .complete,
                   self?.lastConnectionDiagnosticStage != .notRun {
                    self?.lastConnectionDiagnosticStage = .sessionPaused
                }
                if state == .started, self?.isConnectionDiagnosticRunning == true,
                   self?.lastConnectionDiagnosticStage == .sessionPaused {
                    self?.lastConnectionDiagnosticStage = .streamStart
                }
                if state == .stopped {
                    await self?.handleUnexpectedSessionStop()
                    return
                }
            }
        }
        sessionErrorTask = Task { [weak self] in
            for await error in lifetimeErrors {
                guard !Task.isCancelled else { return }
                self?.handleUnexpectedSessionError(error)
                return
            }
        }
        if allowDuringDiagnostic { lastConnectionDiagnosticStage = .sessionStart }
        try session.start()
        guard await waitForSessionStart(startStates, errors: startErrors) else {
            await stopCamera()
            throw MetaWearablesError.sessionStartTimeout
        }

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
        frameToken = camera.stream.videoFramePublisher.listen { [weak self] frame in
            guard let image = frame.makeUIImage(),
                  let jpeg = image.jpegData(compressionQuality: 0.62) else {
                Task { @MainActor [weak self] in
                    guard let self, self.isConnectionDiagnosticRunning else { return }
                    self.lastConnectionDiagnosticStage = .frameDecode
                    self.diagnosticFrameContinuation?.yield(.frameDecodeFailed)
                }
                return
            }
            Task { @MainActor [weak self] in
                self?.publishFrame(jpeg)
            }
        }
        stateToken = camera.stream.statePublisher.listen { [weak self] state in
            Task { @MainActor [weak self] in
                guard let self else { return }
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
                          self.lastConnectionDiagnosticStage != .complete else { return }
                    if self.lastConnectionDiagnosticStage == .firstFrame
                        || self.lastConnectionDiagnosticStage == .frameDecode
                        || self.lastConnectionDiagnosticStage == .sessionPaused
                        || self.lastConnectionDiagnosticStage == .streamPaused {
                        self.lastConnectionDiagnosticStage = .streamFailure
                    }
                    self.diagnosticFrameContinuation?.yield(.failed)
                default:
                    break
                }
            }
        }
        errorToken = camera.stream.errorPublisher.listen { [weak self] error in
            Task { @MainActor [weak self] in
                guard let self else { return }
                if self.isConnectionDiagnosticRunning {
                    if self.lastConnectionDiagnosticStage == .firstFrame
                        || self.lastConnectionDiagnosticStage == .frameDecode
                        || self.lastConnectionDiagnosticStage == .sessionPaused
                        || self.lastConnectionDiagnosticStage == .streamPaused {
                        self.lastConnectionDiagnosticStage = .streamFailure
                    }
                    self.diagnosticFrameContinuation?.yield(.failed)
                    return
                }
                self.lastError = error.localizedDescription
                self.onCameraStreamFailure?(error.localizedDescription)
            }
        }
        if allowDuringDiagnostic { lastConnectionDiagnosticStage = .streamStart }
        camera.stream.start()
    }

    @discardableResult
    func stopCamera() async -> Bool {
        sessionTask?.cancel()
        sessionTask = nil
        sessionErrorTask?.cancel()
        sessionErrorTask = nil
        frameHandler = nil
        latestFrame = nil
        lastFrameTime = .distantPast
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
                lastError = L("meta.session_stop_timeout")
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
        case .cameraStreamOK: .complete
        case .cameraStreamFailed, .cameraStreamTimeout: .firstFrame
        case .cameraStopFailed: .sessionStop
        case .cameraBusy: .busy
        }
    }

    private func waitForSessionStart(
        _ states: AsyncStream<DeviceSessionState>,
        errors: AsyncStream<DeviceSessionError>
    ) async -> Bool {
        await withTaskGroup(of: Bool.self) { group in
            group.addTask {
                for await state in states {
                    if state == .started { return true }
                    if state == .stopped { return false }
                }
                return false
            }
            group.addTask {
                for await _ in errors { return false }
                return false
            }
            group.addTask {
                try? await Task.sleep(for: .seconds(15))
                return false
            }
            let started = await group.next() ?? false
            group.cancelAll()
            return started
        }
    }

    private func updateRegistrationState(_ state: RegistrationState) {
        registrationState = state
        guard state == .registered else {
            cameraPermissionCheckGeneration &+= 1
            hasCameraPermission = false
            hasCheckedCameraPermission = false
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
        lastError = message
        onVoiceInvocationError?(message)
    }

    private func publishFrame(_ data: Data) {
        guard Date().timeIntervalSince(lastFrameTime) >= 1 else { return }
        lastFrameTime = Date()
        latestFrame = data
        frameHandler?(data)
    }

    private func handleUnexpectedSessionStop() async {
        let isDiagnostic = isConnectionDiagnosticRunning
        if isDiagnostic {
            if lastConnectionDiagnosticStage == .firstFrame
                || lastConnectionDiagnosticStage == .frameDecode
                || lastConnectionDiagnosticStage == .sessionPaused
                || lastConnectionDiagnosticStage == .streamPaused {
                lastConnectionDiagnosticStage = .streamFailure
            }
            diagnosticFrameContinuation?.yield(.failed)
        }
        await frameToken?.cancel()
        await stateToken?.cancel()
        await errorToken?.cancel()
        frameToken = nil
        stateToken = nil
        errorToken = nil
        sessionErrorTask?.cancel()
        sessionErrorTask = nil
        cameraCapability = nil
        deviceSession = nil
        sessionTask = nil
        frameHandler = nil
        latestFrame = nil
        if !isDiagnostic { onUnexpectedSessionStop?() }
    }

    private func handleUnexpectedSessionError(_ error: DeviceSessionError) {
        guard deviceSession != nil else { return }
        if isConnectionDiagnosticRunning {
            guard lastConnectionDiagnosticStage != .sessionStop,
                  lastConnectionDiagnosticStage != .complete else { return }
            if lastConnectionDiagnosticStage == .firstFrame
                || lastConnectionDiagnosticStage == .frameDecode
                || lastConnectionDiagnosticStage == .sessionPaused
                || lastConnectionDiagnosticStage == .streamPaused {
                lastConnectionDiagnosticStage = .streamFailure
            }
            diagnosticFrameContinuation?.yield(.failed)
        } else {
            lastError = error.localizedDescription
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
