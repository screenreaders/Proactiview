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

private actor DiagnosticProbeCallRecorder {
    private var recorded: [String] = []

    func record(_ name: String) {
        recorded.append(name)
    }

    func calls() -> [String] { recorded }
}

@MainActor
final class DeviceDiagnosticsExecutionTests: XCTestCase {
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
