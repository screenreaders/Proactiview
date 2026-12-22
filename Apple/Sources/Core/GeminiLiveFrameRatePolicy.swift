import Foundation
import VenaLiveCore

enum GeminiLiveFrameRatePolicy {
    static let maximumFramesPerSecond = Int(vena_live_frame_rate_maximum_fps())
    static let minimumFrameInterval: TimeInterval = 1.0 / Double(maximumFramesPerSecond)

    static func canPublish(lastFrameUptime: TimeInterval?, now: TimeInterval) -> Bool {
        guard let nowUptimeNanoseconds = uptimeNanoseconds(now) else { return false }
        let lastFrameUptimeNanoseconds: Int64
        if let lastFrameUptime {
            guard let nanoseconds = uptimeNanoseconds(lastFrameUptime) else { return false }
            lastFrameUptimeNanoseconds = nanoseconds
        } else {
            lastFrameUptimeNanoseconds = Int64.min
        }
        return canPublishNanoseconds(
            lastFrameUptimeNanoseconds: lastFrameUptimeNanoseconds,
            nowUptimeNanoseconds: nowUptimeNanoseconds
        )
    }

    static func canPublishNanoseconds(
        lastFrameUptimeNanoseconds: Int64,
        nowUptimeNanoseconds: Int64
    ) -> Bool {
        vena_live_frame_rate_can_publish(
            lastFrameUptimeNanoseconds,
            nowUptimeNanoseconds
        ) != 0
    }

    private static func uptimeNanoseconds(_ uptime: TimeInterval) -> Int64? {
        guard uptime.isFinite, uptime >= 0 else { return nil }
        let nanoseconds = uptime * 1_000_000_000
        guard nanoseconds.isFinite, nanoseconds < 9_223_372_036_854_775_808.0 else { return nil }
        return Int64(nanoseconds.rounded(.down))
    }
}
