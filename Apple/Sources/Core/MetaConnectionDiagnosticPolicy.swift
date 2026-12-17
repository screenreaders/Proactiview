import Foundation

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
        case cameraStreamOK
        case cameraStreamFailed
        case cameraStreamTimeout
        case cameraStopFailed
        case cameraBusy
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
