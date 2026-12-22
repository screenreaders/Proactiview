import XCTest
#if canImport(ProactiviewMeta)
@testable import ProactiviewMeta
#else
@testable import Proactiview
#endif

final class DiagnosticsProbePolicyTests: XCTestCase {
    func testFrameRatePolicyAllowsAtMostOneGeminiLiveFramePerSecond() {
        XCTAssertEqual(GeminiLiveFrameRatePolicy.maximumFramesPerSecond, 1)
        XCTAssertEqual(GeminiLiveFrameRatePolicy.minimumFrameInterval, 1.0, accuracy: 0.000_001)
        XCTAssertTrue(GeminiLiveFrameRatePolicy.canPublish(lastFrameUptime: nil, now: 10))
        XCTAssertFalse(GeminiLiveFrameRatePolicy.canPublish(lastFrameUptime: 10, now: 10 + 1.0 / 7.0))
        XCTAssertFalse(GeminiLiveFrameRatePolicy.canPublish(lastFrameUptime: 10, now: 10.999_999))
        XCTAssertTrue(GeminiLiveFrameRatePolicy.canPublish(lastFrameUptime: 10, now: 11))
    }

    func testFrameRatePolicyRejectsInvalidOrBackwardClockReadings() {
        XCTAssertFalse(GeminiLiveFrameRatePolicy.canPublish(lastFrameUptime: 10, now: 9))
        XCTAssertFalse(GeminiLiveFrameRatePolicy.canPublish(lastFrameUptime: 10, now: .nan))
        XCTAssertFalse(GeminiLiveFrameRatePolicy.canPublish(lastFrameUptime: .infinity, now: 11))
    }

    func testDiagnosticStatusRecordsStartTimeAndFinalOutcome() {
        var status = DiagnosticTestStatus()
        XCTAssertEqual(status.state, .notRun)
        XCTAssertNil(status.startedAt)

        let start = Date(timeIntervalSince1970: 123)
        status.begin(at: start)
        XCTAssertEqual(status.state, .running)
        XCTAssertEqual(status.startedAt, start)

        status.finish(.success)
        XCTAssertEqual(status.state, .success)
        XCTAssertEqual(status.startedAt, start)
    }

    func testDiagnosticStatusCannotFinishAsNotRunOrStillRunning() {
        var status = DiagnosticTestStatus()
        status.begin(at: Date(timeIntervalSince1970: 1))
        status.finish(.notRun)
        XCTAssertEqual(status.state, .running)
        status.finish(.running)
        XCTAssertEqual(status.state, .running)
    }

    func testCameraFrameRecoveryClearsOnlyCameraOrSessionErrors() {
        XCTAssertTrue(MetaWearablesDiagnosticErrorSource.cameraStream.isClearedByCameraFrame)
        XCTAssertTrue(MetaWearablesDiagnosticErrorSource.cameraSession.isClearedByCameraFrame)
        XCTAssertFalse(MetaWearablesDiagnosticErrorSource.configuration.isClearedByCameraFrame)
        XCTAssertFalse(MetaWearablesDiagnosticErrorSource.voiceInvocation.isClearedByCameraFrame)
    }
}
