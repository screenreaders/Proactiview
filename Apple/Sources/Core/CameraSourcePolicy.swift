import Foundation

enum CameraSourcePolicy {
    enum Source: Equatable, Sendable {
        case waiting
        case phone
        case meta
    }

    static func canReuseActiveMetaCamera(
        activeQuality: CameraFrameQuality?,
        requestedQuality: CameraFrameQuality
    ) -> Bool {
        activeQuality == requestedQuality
    }

    static func preferredSource(
        automaticSelectionEnabled: Bool,
        connectionStateKnown: Bool,
        glassesConnected: Bool,
        metaCameraUnavailableForCurrentConnection: Bool = false
    ) -> Source {
        guard automaticSelectionEnabled else { return .phone }
        guard connectionStateKnown else { return .waiting }
        guard !metaCameraUnavailableForCurrentConnection else { return .phone }
        return glassesConnected ? .meta : .phone
    }
}
