import Foundation

enum CameraDiagnosticStage: String, CaseIterable {
    case notRun = "not_run"
    case sdkInitialization = "sdk_initialization"
    case appRegistration = "app_registration"
    case deviceMonitoring = "device_monitoring"
    case deviceConnection = "device_connection"
    case cameraPermissionCheck = "camera_permission_check"
    case cameraPermissionDenied = "camera_permission_denied"
    case sessionCreate = "session_create"
    case sessionStart = "session_start"
    case glassesAppUpdateRequired = "glasses_app_update_required"
    case sessionPaused = "session_paused"
    case cameraCapability = "camera_capability"
    case streamStart = "stream_start"
    case streamPaused = "stream_paused"
    case streamFailure = "stream_failure"
    case firstFrame = "first_frame"
    case frameDecode = "frame_decode"
    case sessionStop = "session_stop"
    case complete = "complete"
    case busy = "busy"
    case unavailable = "unavailable"

    var code: String { rawValue }
}

struct MetaCameraSessionGeneration {
    private(set) var value: UInt64 = 0

    mutating func beginNewSession() -> UInt64 {
        value &+= 1
        return value
    }

    @discardableResult
    mutating func invalidate() -> UInt64 {
        value &+= 1
        return value
    }

    func isCurrent(_ generation: UInt64) -> Bool {
        generation == value
    }
}

enum MetaConnectionDiagnosticPolicy {
    enum AvailabilityStatus: Equatable {
        case unknown
        case notDetected
        case detected
    }

    enum Result: Equatable {
        case unavailable
        case connectionUnknown
        case appNotRegistered
        case glassesNotConnected
        case cameraPermissionRequired
        case glassesAppUpdateRequired
        case cameraStreamOK
        case cameraStreamFailed
        case cameraStreamTimeout
        case cameraStopFailed
        case cameraBusy
    }

    static func safeErrorCode(domain: String, code: Int) -> String? {
        let allowedDomains: Set<String> = ["MWDATCore.DeviceSession", "MWDATCore.Wearables", "MWDATCamera.Camera"]
        guard allowedDomains.contains(domain), (-9999...9999).contains(code) else { return nil }
        return "sdk_error:\(domain):\(code)"
    }

    static func availabilityStatus(deviceCount: Int?) -> AvailabilityStatus {
        guard let deviceCount else { return .unknown }
        return deviceCount > 0 ? .detected : .notDetected
    }

    static func timeoutResult(sleepCompleted: Bool) -> Result {
        sleepCompleted ? .cameraStreamTimeout : .cameraStreamFailed
    }

    static func cameraPermissionResult(querySucceeded: Bool, granted: Bool) -> Result? {
        guard querySucceeded else { return .unavailable }
        return granted ? nil : .cameraPermissionRequired
    }

    static func preflight(
        registered: Bool,
        connectionKnown: Bool,
        glassesConnected: Bool,
        cameraPermissionGranted: Bool?
    ) -> Result? {
        guard registered else { return .appNotRegistered }
        guard connectionKnown else { return .connectionUnknown }
        guard glassesConnected else { return .glassesNotConnected }
        guard cameraPermissionGranted != false else { return .cameraPermissionRequired }
        return nil
    }
}
