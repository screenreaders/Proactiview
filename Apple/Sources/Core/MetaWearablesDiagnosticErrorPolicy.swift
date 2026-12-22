import Foundation

enum MetaWearablesDiagnosticErrorSource: Equatable {
    case configuration
    case cameraStream
    case cameraSession
    case voiceInvocation

    var isClearedByCameraFrame: Bool {
        switch self {
        case .cameraStream, .cameraSession:
            return true
        case .configuration, .voiceInvocation:
            return false
        }
    }
}
