import XCTest
#if canImport(ProactiviewMeta)
@testable import ProactiviewMeta
#elseif canImport(Proactiview)
@testable import Proactiview
#endif

final class GeminiLiveTransportAPIKeyFailoverTests: XCTestCase {
    func testAttemptChainRetriesOnlyConfirmedPreSetup402WithAnotherKey() {
        XCTAssertTrue(GeminiLiveAPIKeyAttemptChain.shouldTryNextKey(
            statusCode: 402,
            setupComplete: false,
            isResuming: false,
            hasNextKey: true
        ))
        for statusCode in [401, 403, 429, 500] {
            XCTAssertFalse(GeminiLiveAPIKeyAttemptChain.shouldTryNextKey(
                statusCode: statusCode,
                setupComplete: false,
                isResuming: false,
                hasNextKey: true
            ))
        }
        XCTAssertFalse(GeminiLiveAPIKeyAttemptChain.shouldTryNextKey(
            statusCode: nil,
            setupComplete: false,
            isResuming: false,
            hasNextKey: true
        ))
        XCTAssertFalse(GeminiLiveAPIKeyAttemptChain.shouldTryNextKey(
            statusCode: 402,
            setupComplete: true,
            isResuming: false,
            hasNextKey: true
        ))
        XCTAssertFalse(GeminiLiveAPIKeyAttemptChain.shouldTryNextKey(
            statusCode: 402,
            setupComplete: false,
            isResuming: true,
            hasNextKey: true
        ))
        XCTAssertFalse(GeminiLiveAPIKeyAttemptChain.shouldTryNextKey(
            statusCode: 402,
            setupComplete: false,
            isResuming: false,
            hasNextKey: false
        ))
    }

    func testAllRejectedErrorIsSanitizedAndOnlyUsedAtFinalPreSetupKey() {
        XCTAssertTrue(GeminiLiveAPIKeyAttemptChain.allKeysRejected(
            statusCode: 402,
            setupComplete: false,
            isResuming: false,
            hasNextKey: false
        ))
        XCTAssertFalse(GeminiLiveAPIKeyAttemptChain.allKeysRejected(
            statusCode: 402,
            setupComplete: false,
            isResuming: false,
            hasNextKey: true
        ))
        XCTAssertFalse(GeminiLiveAPIKeyAttemptChain.allKeysRejected(
            statusCode: 402,
            setupComplete: false,
            isResuming: true,
            hasNextKey: false
        ))
        let error = GeminiLiveError.allAPIKeysRejected.localizedDescription
        XCTAssertEqual(error, "Gemini Live: wszystkie klucze API zostały odrzucone (HTTP 402).")
        XCTAssertFalse(error.contains("synthetic"))
    }
}
