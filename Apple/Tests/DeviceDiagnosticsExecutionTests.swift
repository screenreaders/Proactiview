import XCTest
#if canImport(ProactiviewMeta)
@testable import ProactiviewMeta
#else
@testable import Proactiview
#endif

@MainActor
private final class DiagnosticProbeSequence {
    private var remaining: [DiagnosticTestState]
    private(set) var callCount = 0

    init(_ results: [DiagnosticTestState]) {
        remaining = results
    }

    func next() async -> DiagnosticTestState {
        callCount += 1
        guard !remaining.isEmpty else { return .failure }
        return remaining.removeFirst()
    }
}

@MainActor
private final class DiagnosticProbeGate {
    private var continuation: CheckedContinuation<DiagnosticTestState, Never>?

    func wait(started: @escaping () -> Void) async -> DiagnosticTestState {
        await withCheckedContinuation { continuation in
            self.continuation = continuation
            started()
        }
    }

    func finish(_ result: DiagnosticTestState) {
        continuation?.resume(returning: result)
        continuation = nil
    }
}

private actor DiagnosticProbeCallRecorder {
    private var recorded: [String] = []

    func record(_ name: String) {
        recorded.append(name)
    }

    func calls() -> [String] { recorded }
}

@MainActor
final class DeviceDiagnosticsExecutionTests: XCTestCase {
#if targetEnvironment(simulator)
    func testPhoneCameraDiagnosticReportsUnavailableWithoutStartingHardwareCapture() async {
        let model = AppModel()

        await model.runPhoneCameraDiagnostic()

        XCTAssertEqual(model.phoneCameraDiagnostic.state, .unavailable)
        XCTAssertFalse(model.isDeviceDiagnosticRunning)
    }
#endif

    func testPhoneCameraDiagnosticRefreshesFailureToSuccess() async {
        let sequence = DiagnosticProbeSequence([.failure, .success])
        let model = AppModel(diagnosticProbeOverrides: DeviceDiagnosticProbeOverrides(
            phoneCamera: { await sequence.next() },
            microphone: { .success },
            geminiConnection: { .success }
        ))

        await model.runPhoneCameraDiagnostic()
        XCTAssertEqual(model.phoneCameraDiagnostic.state, .failure)
        await model.runPhoneCameraDiagnostic()

        XCTAssertEqual(sequence.callCount, 2)
        XCTAssertEqual(model.phoneCameraDiagnostic.state, .success)
        XCTAssertEqual(model.microphoneDiagnostic.state, .notRun)
        XCTAssertEqual(model.geminiConnectionDiagnostic.state, .notRun)
    }

    func testMicrophoneDiagnosticRefreshesFailureToSuccess() async {
        let sequence = DiagnosticProbeSequence([.failure, .success])
        let model = AppModel(diagnosticProbeOverrides: DeviceDiagnosticProbeOverrides(
            phoneCamera: { .success },
            microphone: { await sequence.next() },
            geminiConnection: { .success }
        ))

        await model.runMicrophoneDiagnostic()
        XCTAssertEqual(model.microphoneDiagnostic.state, .failure)
        await model.runMicrophoneDiagnostic()

        XCTAssertEqual(sequence.callCount, 2)
        XCTAssertEqual(model.microphoneDiagnostic.state, .success)
        XCTAssertEqual(model.phoneCameraDiagnostic.state, .notRun)
        XCTAssertEqual(model.geminiConnectionDiagnostic.state, .notRun)
    }

    func testGeminiConnectionDiagnosticRefreshesFailureToSuccess() async {
        let sequence = DiagnosticProbeSequence([.failure, .success])
        let model = AppModel(diagnosticProbeOverrides: DeviceDiagnosticProbeOverrides(
            phoneCamera: { .success },
            microphone: { .success },
            geminiConnection: { await sequence.next() }
        ))

        await model.runGeminiConnectionDiagnostic()
        XCTAssertEqual(model.geminiConnectionDiagnostic.state, .failure)
        await model.runGeminiConnectionDiagnostic()

        XCTAssertEqual(sequence.callCount, 2)
        XCTAssertEqual(model.geminiConnectionDiagnostic.state, .success)
        XCTAssertEqual(model.phoneCameraDiagnostic.state, .notRun)
        XCTAssertEqual(model.microphoneDiagnostic.state, .notRun)
    }

    func testReturningToDiagnosticsClearsCompletedResultsAndTimestamps() async {
        let model = AppModel(diagnosticProbeOverrides: DeviceDiagnosticProbeOverrides(
            phoneCamera: { .success },
            microphone: { .permissionRequired },
            geminiConnection: { .failure }
        ))
        await model.runPhoneCameraDiagnostic()
        await model.runMicrophoneDiagnostic()
        await model.runGeminiConnectionDiagnostic()
        XCTAssertEqual(model.phoneCameraDiagnostic.state, .success)
        XCTAssertNotNil(model.phoneCameraDiagnostic.startedAt)
        XCTAssertEqual(model.microphoneDiagnostic.state, .permissionRequired)
        XCTAssertEqual(model.geminiConnectionDiagnostic.state, .failure)

        model.invalidateDeviceDiagnosticResults()

        XCTAssertEqual(model.phoneCameraDiagnostic.state, .notRun)
        XCTAssertNil(model.phoneCameraDiagnostic.startedAt)
        XCTAssertEqual(model.microphoneDiagnostic.state, .notRun)
        XCTAssertNil(model.microphoneDiagnostic.startedAt)
        XCTAssertEqual(model.geminiConnectionDiagnostic.state, .notRun)
        XCTAssertNil(model.geminiConnectionDiagnostic.startedAt)
    }

    func testReturningToDiagnosticsPreservesAnInFlightTest() async {
        let started = expectation(description: "diagnostic probe started")
        let gate = DiagnosticProbeGate()
        let model = AppModel(diagnosticProbeOverrides: DeviceDiagnosticProbeOverrides(
            phoneCamera: { await gate.wait { started.fulfill() } },
            microphone: { .success },
            geminiConnection: { .success }
        ))
        let task = Task { await model.runPhoneCameraDiagnostic() }
        await fulfillment(of: [started], timeout: 1)
        XCTAssertEqual(model.phoneCameraDiagnostic.state, .running)
        let startTime = model.phoneCameraDiagnostic.startedAt

        model.invalidateDeviceDiagnosticResults()

        XCTAssertEqual(model.phoneCameraDiagnostic.state, .running)
        XCTAssertEqual(model.phoneCameraDiagnostic.startedAt, startTime)
        gate.finish(.success)
        await task.value
        XCTAssertEqual(model.phoneCameraDiagnostic.state, .success)
    }

    func testRunAllExecutesEachDiagnosticProbeOnceInOrder() async {
        let recorder = DiagnosticProbeCallRecorder()
        let model = AppModel(diagnosticProbeOverrides: DeviceDiagnosticProbeOverrides(
            phoneCamera: { await recorder.record("camera"); return .success },
            microphone: { await recorder.record("microphone"); return .success },
            geminiConnection: { await recorder.record("gemini"); return .success }
        ))

        await model.runAllDeviceDiagnostics()

        let recordedCalls = await recorder.calls()
        XCTAssertEqual(recordedCalls, ["camera", "microphone", "gemini"])
        XCTAssertEqual(model.phoneCameraDiagnostic.state, .success)
        XCTAssertEqual(model.microphoneDiagnostic.state, .success)
        XCTAssertEqual(model.geminiConnectionDiagnostic.state, .success)
        XCTAssertFalse(model.isDeviceDiagnosticRunning)
    }
}
