import Foundation

enum GeminiLiveFrameRatePolicy {
    static let maximumFramesPerSecond = 1
    static let minimumFrameInterval: TimeInterval = 1.0 / Double(maximumFramesPerSecond)

    static func canPublish(lastFrameUptime: TimeInterval?, now: TimeInterval) -> Bool {
        guard now.isFinite else { return false }
        guard let lastFrameUptime else { return true }
        guard lastFrameUptime.isFinite, now >= lastFrameUptime else { return false }
        return now - lastFrameUptime >= minimumFrameInterval
    }
}
