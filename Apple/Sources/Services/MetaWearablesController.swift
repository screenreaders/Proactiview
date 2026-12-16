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
    @Published private(set) var lastError: String?

    private let wearables: (any WearablesInterface)?
    private var selector: AutoDeviceSelector?
    private var registrationTask: Task<Void, Never>?
    private var deviceTask: Task<Void, Never>?
    private var sessionTask: Task<Void, Never>?
    private var deviceSession: DeviceSession?
    private var cameraCapability: Camera?
    private var frameToken: (any AnyListenerToken)?
    private var errorToken: (any AnyListenerToken)?
    private var frameHandler: (@MainActor (Data) -> Void)?
    private var lastFrameTime = Date.distantPast
    private var latestFrame: Data?

    var onConnectionChange: (@MainActor (Bool) -> Void)?
    var onUnexpectedSessionStop: (@MainActor () -> Void)?
    var onCameraStreamFailure: (@MainActor (String) -> Void)?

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
        guard let wearables, registrationTask == nil, deviceTask == nil, lastError == nil else { return }
        registrationTask = Task { [weak self, wearables] in
            for await state in wearables.registrationStateStream() {
                guard !Task.isCancelled else { return }
                self?.registrationState = state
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

    func handleURL(_ url: URL) async throws -> Bool {
        guard MetaURLPolicy.shouldHandle(url) else { return false }
        guard let wearables else { throw MetaWearablesError.sdkNotConfigured }
        let accepted = try await wearables.handleUrl(url)
        if accepted {
            registrationState = wearables.registrationState
        }
        return accepted
    }

    func checkCameraPermission() async -> Bool {
        guard let wearables, registrationState == .registered else {
            hasCameraPermission = false
            hasCheckedCameraPermission = false
            return false
        }
        do {
            hasCameraPermission = try await wearables.checkPermissionStatus(.camera) == .granted
            hasCheckedCameraPermission = true
        } catch {
            lastError = error.localizedDescription
            hasCameraPermission = false
            hasCheckedCameraPermission = true
        }
        return hasCameraPermission
    }

    func requestCameraPermission() async throws -> Bool {
        guard let wearables, registrationState == .registered else {
            throw MetaWearablesError.appNotRegistered
        }
        let status = try await wearables.requestPermission(.camera)
        hasCameraPermission = status == .granted
        hasCheckedCameraPermission = true
        return hasCameraPermission
    }

    func startCamera(
        quality: CameraFrameQuality,
        frameHandler: @escaping @MainActor (Data) -> Void
    ) async throws {
        guard let wearables, isDeviceConnected else { throw MetaWearablesError.noConnectedGlasses }
        guard await checkCameraPermission() else { throw MetaWearablesError.cameraPermissionRequired }
        guard await stopCamera() else { throw MetaWearablesError.sessionStopTimeout }

        let selector = self.selector ?? AutoDeviceSelector(wearables: wearables)
        self.selector = selector
        let session = try wearables.createSession(deviceSelector: selector)
        deviceSession = session
        let states = session.stateStream()
        try session.start()
        guard await waitForSessionStart(states) else {
            await stopCamera()
            throw MetaWearablesError.sessionStartTimeout
        }

        let configuration = StreamConfiguration(
            videoCodec: .raw,
            resolution: quality.metaResolution,
            frameRate: 2
        )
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
                  let jpeg = image.jpegData(compressionQuality: 0.62) else { return }
            Task { @MainActor [weak self] in
                self?.publishFrame(jpeg)
            }
        }
        errorToken = camera.stream.errorPublisher.listen { [weak self] error in
            Task { @MainActor [weak self] in
                self?.lastError = error.localizedDescription
                self?.onCameraStreamFailure?(error.localizedDescription)
            }
        }
        camera.stream.start()
        sessionTask = Task { [weak self, session] in
            for await state in session.stateStream() {
                guard !Task.isCancelled else { return }
                if state == .stopped {
                    await self?.handleUnexpectedSessionStop()
                    return
                }
            }
        }
    }

    @discardableResult
    func stopCamera() async -> Bool {
        sessionTask?.cancel()
        sessionTask = nil
        frameHandler = nil
        latestFrame = nil
        lastFrameTime = .distantPast
        await frameToken?.cancel()
        await errorToken?.cancel()
        frameToken = nil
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

    private func waitForSessionStart(_ states: AsyncStream<DeviceSessionState>) async -> Bool {
        await withTaskGroup(of: Bool.self) { group in
            group.addTask {
                for await state in states {
                    if state == .started { return true }
                    if state == .stopped { return false }
                }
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

    private func updateConnectionState(for identifier: DeviceIdentifier?) {
        let connected = identifier.flatMap { wearables?.deviceForIdentifier($0)?.linkState == .connected } ?? false
        guard connected != isDeviceConnected else { return }
        isDeviceConnected = connected
        onConnectionChange?(connected)
    }

    private func publishFrame(_ data: Data) {
        guard Date().timeIntervalSince(lastFrameTime) >= 1 else { return }
        lastFrameTime = Date()
        latestFrame = data
        frameHandler?(data)
    }

    private func handleUnexpectedSessionStop() async {
        await frameToken?.cancel()
        await errorToken?.cancel()
        cameraCapability = nil
        deviceSession = nil
        frameToken = nil
        errorToken = nil
        sessionTask = nil
        frameHandler = nil
        latestFrame = nil
        onUnexpectedSessionStop?()
    }
}

private enum MetaWearablesError: LocalizedError {
    case appNotRegistered
    case noConnectedGlasses
    case cameraPermissionRequired
    case sessionStartTimeout
    case sessionStopTimeout
    case cameraUnavailable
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
