import Foundation

enum GeminiAPIKeyFailoverPolicy {
    static func shouldTryNextKey(
        statusCode: Int?,
        setupComplete: Bool,
        isResuming: Bool,
        hasNextKey: Bool
    ) -> Bool {
        statusCode == 402 && !setupComplete && !isResuming && hasNextKey
    }
}
