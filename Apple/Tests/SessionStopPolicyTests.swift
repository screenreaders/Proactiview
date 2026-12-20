import XCTest
#if canImport(ProactiviewMeta)
@testable import ProactiviewMeta
#elseif canImport(Proactiview)
@testable import Proactiview
#endif

final class SessionStopPolicyTests: XCTestCase {
    func testWaitsForStoppedStateBeforeReturningSuccess() async {
        let states = AsyncStream<String> { continuation in
            continuation.yield("starting")
            continuation.yield("stopped")
            continuation.finish()
        }

        let didStop = await SessionStopPolicy.waitForStop(
            states: states,
            stoppedState: "stopped",
            timeout: .seconds(1)
        )

        XCTAssertTrue(didStop)
    }

    func testDoesNotTreatStreamEndWithoutStoppedStateAsSuccess() async {
        let states = AsyncStream<String> { continuation in
            continuation.yield("starting")
            continuation.yield("paused")
            continuation.finish()
        }

        let didStop = await SessionStopPolicy.waitForStop(
            states: states,
            stoppedState: "stopped",
            timeout: .seconds(1)
        )

        XCTAssertFalse(didStop)
    }
}
