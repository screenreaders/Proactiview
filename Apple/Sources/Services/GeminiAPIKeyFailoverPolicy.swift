import Foundation
import VenaLiveCore

enum GeminiAPIKeyFailoverPolicy {
    enum Decision: Int, Equatable {
        case none = 0
        case tryNext = 1
        case exhausted = 2
    }

    static func decision(
        statusCode: Int?,
        setupComplete: Bool,
        isResuming: Bool,
        hasNextKey: Bool
    ) -> Decision {
        let narrowedStatusCode: Int32
        if let statusCode, let value = Int32(exactly: statusCode) {
            narrowedStatusCode = value
        } else {
            narrowedStatusCode = 0
        }
        let rawDecision = vena_live_api_key_failover_decision(
            statusCode == nil ? 0 : 1,
            narrowedStatusCode,
            setupComplete ? 1 : 0,
            isResuming ? 1 : 0,
            hasNextKey ? 1 : 0
        )
        return Decision(rawValue: Int(rawDecision)) ?? .none
    }

    static func shouldTryNextKey(
        statusCode: Int?,
        setupComplete: Bool,
        isResuming: Bool,
        hasNextKey: Bool
    ) -> Bool {
        decision(
            statusCode: statusCode,
            setupComplete: setupComplete,
            isResuming: isResuming,
            hasNextKey: hasNextKey
        ) == .tryNext
    }

    static func allKeysRejected(
        statusCode: Int?,
        setupComplete: Bool,
        isResuming: Bool,
        hasNextKey: Bool
    ) -> Bool {
        decision(
            statusCode: statusCode,
            setupComplete: setupComplete,
            isResuming: isResuming,
            hasNextKey: hasNextKey
        ) == .exhausted
    }
}
