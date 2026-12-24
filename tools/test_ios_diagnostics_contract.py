#!/usr/bin/env python3
"""Host-side source contract for iOS diagnostic freshness and execution."""

from pathlib import Path
import unittest

ROOT = Path(__file__).resolve().parents[1]


class IOSDiagnosticsContractTests(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.root_view = (ROOT / "Apple/Sources/App/RootView.swift").read_text(encoding="utf-8")
        cls.app_model = (ROOT / "Apple/Sources/App/AppModel.swift").read_text(encoding="utf-8")
        cls.controller = (ROOT / "Apple/Sources/Services/MetaWearablesController.swift").read_text(encoding="utf-8")

    def test_meta_permission_refresh_preserves_prior_diagnostic_error(self):
        permission_check = self.controller.split("func checkCameraPermission() async -> Bool", 1)[1].split("private func checkCameraPermissionForDiagnostic", 1)[0]
        self.assertNotIn("lastConnectionDiagnosticErrorCode = nil", permission_check)
        self.assertNotIn('lastConnectionDiagnosticErrorCode = "camera_permission_query_failed"', permission_check)
        self.assertIn("metaDiagnosticResult = nil", self.root_view)
        self.assertIn("onChange(of: model.metaWearables.hasCameraPermission)", self.root_view)
        self.assertIn("onAppear", self.root_view)
        self.assertIn("phase == .active", self.root_view)

    def test_permission_refresh_never_mutates_diagnostic_error(self):
        permission_check = self.controller.split("func checkCameraPermission() async -> Bool", 1)[1].split("private func checkCameraPermissionForDiagnostic", 1)[0]
        self.assertNotIn("lastConnectionDiagnosticErrorCode", permission_check)
        self.assertNotIn("diagnosticReservationGeneration", permission_check)
        self.assertIn("guard generation == cameraPermissionCheckGeneration", permission_check)
        self.assertIn("cameraPermissionCheckFailed = true", permission_check)

    def test_permission_refresh_invalidates_old_result_before_query(self):
        refresh = self.root_view.split("private func refreshMetaCameraPermissionStatus()", 1)[1].split("#endif", 1)[0]
        self.assertIn("invalidateMetaDiagnosticResult()", refresh)
        self.assertLess(refresh.index("invalidateMetaDiagnosticResult()"), refresh.index("Task {"))

        invalidation = self.root_view.split("private func invalidateMetaDiagnosticResult()", 1)[1].split("private func", 1)[0]
        self.assertIn("!isAllDiagnosticTestsRunning", invalidation)
        self.assertIn("!model.metaWearables.isConnectionDiagnosticRunning", invalidation)
        self.assertIn("metaDiagnosticResult = nil", invalidation)
        self.assertIn("invalidateConnectionDiagnosticResultForPermissionRefresh()", invalidation)

        controller_invalidation = self.controller.split(
            "func invalidateConnectionDiagnosticResultForPermissionRefresh()", 1
        )[1].split("func checkCameraPermission()", 1)[0]
        self.assertIn("guard !isConnectionDiagnosticRunning", controller_invalidation)
        self.assertIn("lastConnectionDiagnosticStage = .notRun", controller_invalidation)
        self.assertIn("lastConnectionDiagnosticErrorCode = nil", controller_invalidation)

    def test_copied_report_separates_current_permission_from_last_meta_test(self):
        report = self.app_model.split("func diagnosticLogText()", 1)[1].split(
            "private func diagnosticTimestamp", 1
        )[0]
        for state in ("hasCheckedCameraPermission", "cameraPermissionCheckFailed", "hasCameraPermission"):
            self.assertIn(state, report)
        self.assertIn("ostatni test DAT", report)

    def test_permission_check_does_not_clear_visible_stream_or_voice_error(self):
        permission_check = self.controller.split("func checkCameraPermission() async -> Bool", 1)[1].split("private func checkCameraPermissionForDiagnostic", 1)[0]
        self.assertNotIn("lastError = nil", permission_check)
        self.assertNotIn("lastError = error.localizedDescription", permission_check)
        self.assertIn("private func publishFrame(_ data: Data, generation: UInt64)", self.controller)

    def test_valid_current_frame_clears_only_camera_session_error(self):
        publish_frame = self.controller.split("private func publishFrame(_ data: Data, generation: UInt64)", 1)[1].split("private func handleUnexpectedSessionStop", 1)[0]
        self.assertIn("sessionCallbackGeneration.isCurrent(generation)", publish_frame)
        self.assertIn("if !isConnectionDiagnosticRunning", publish_frame)
        self.assertIn("clearRecoveredCameraError()", publish_frame)
        self.assertNotIn("lastError = nil", publish_frame)
        self.assertIn("frameHandler?(data)", publish_frame)

    def test_injected_device_diagnostic_probes_have_executable_refresh_coverage(self):
        tests = (ROOT / "Apple/Tests/DeviceDiagnosticsExecutionTests.swift").read_text(encoding="utf-8")
        self.assertIn("diagnosticProbeOverrides", self.app_model)
        for name in (
            "testPhoneCameraDiagnosticRefreshesFailureToSuccess",
            "testMicrophoneDiagnosticRefreshesFailureToSuccess",
            "testGeminiConnectionDiagnosticRefreshesFailureToSuccess",
            "testRunAllExecutesEachDiagnosticProbeOnceInOrder",
        ):
            self.assertIn(name, tests)
        runner = (ROOT / "Apple/Sources/App/ProactiviewApp.swift").read_text(encoding="utf-8")
        self.assertIn("-ui-test-deterministic-diagnostics", runner)
        self.assertIn("DeviceDiagnosticProbeOverrides", runner)
        self.assertIn("diagnosticProbeOverrides:", runner)

    def test_phone_camera_diagnostic_fails_closed_on_simulator_before_avfoundation_start(self):
        method = self.app_model.split("func runPhoneCameraDiagnostic() async {", 1)[1].split(
            "func runMicrophoneDiagnostic() async {", 1
        )[0]

        self.assertIn("#if targetEnvironment(simulator)", method)
        simulator_branch = method.split("#if targetEnvironment(simulator)", 1)[1].split("#else", 1)[0]
        self.assertIn("phoneCameraDiagnostic.finish(.unavailable)", simulator_branch)
        self.assertNotIn("camera.start(", simulator_branch)
        self.assertLess(method.index("#if targetEnvironment(simulator)"), method.index("camera.start("))

    def test_device_diagnostics_are_invalidated_on_return_without_clearing_running(self):
        diagnostics_view = self.root_view.split("struct DiagnosticsView", 1)[1]
        on_appear = diagnostics_view.split(".onAppear {", 1)[1].split(
            ".onChange(of: scenePhase)", 1
        )[0]
        active_phase = diagnostics_view.split(".onChange(of: scenePhase)", 1)[1].split(
            "#if canImport(MWDATCore) && canImport(MWDATCamera)", 1
        )[0]
        self.assertIn("model.invalidateDeviceDiagnosticResults()", on_appear)
        self.assertIn("model.invalidateDeviceDiagnosticResults()", active_phase)

        invalidation = self.app_model.split("func invalidateDeviceDiagnosticResults()", 1)[1].split(
            "func runPhoneCameraDiagnostic()", 1
        )[0]
        for name in (
            "phoneCameraDiagnostic.resetIfNotRunning()",
            "microphoneDiagnostic.resetIfNotRunning()",
            "geminiConnectionDiagnostic.resetIfNotRunning()",
        ):
            self.assertIn(name, invalidation)
        status = (ROOT / "Apple/Sources/Core/DiagnosticTestStatus.swift").read_text(encoding="utf-8")
        self.assertIn("mutating func resetIfNotRunning()", status)
        self.assertIn("guard state != .running else { return }", status)

    def test_run_all_executes_three_device_diagnostics(self):
        runner = self.root_view.split("private func runAllDiagnosticTests()", 1)[1].split("private func refreshSystemPermissionStatuses", 1)[0]
        meta = runner.split("#if canImport(MWDATCore) && canImport(MWDATCamera)", 1)[1]
        self.assertIn("await model.runAllDeviceDiagnostics()", runner)
        self.assertIn("runConnectionDiagnostic(", meta)
        self.assertLess(runner.index("await model.runAllDeviceDiagnostics()"), runner.index("runConnectionDiagnostic("))
        self.assertIn("diagnostics.run-all-tests.status", self.root_view)
        self.assertIn("isAllDiagnosticTestsRunning", runner)
        self.assertIn("runMetaDiagnosticForRunAll()", meta)
        meta_probe = self.root_view.split("private func runMetaDiagnosticForRunAll()", 1)[1].split("private func refreshSystemPermissionStatuses", 1)[0]
        self.assertIn('if ProcessInfo.processInfo.arguments.contains("-ui-test-deterministic-diagnostics")', meta_probe)
        debug_seam = meta_probe.split("#if DEBUG", 1)[1].split("#endif", 1)[0]
        self.assertIn("return .unavailable", debug_seam)
        self.assertIn('ProcessInfo.processInfo.arguments.contains("-ui-test-deterministic-diagnostics")', debug_seam)
        self.assertIn("return await model.metaWearables.runConnectionDiagnostic(", meta_probe)
        self.assertEqual(runner.count("metaDiagnosticResult = await runMetaDiagnosticForRunAll()"), 1)

    def test_all_diagnostics_runs_camera_microphone_and_gemini_once(self):
        suite = self.app_model.split("func runAllDeviceDiagnostics() async {", 1)[1].split(
            "private var microphonePermissionIsGranted", 1
        )[0]
        calls = (
            "await runPhoneCameraDiagnostic()",
            "await runMicrophoneDiagnostic()",
            "await runGeminiConnectionDiagnostic()",
        )
        positions = [suite.find(call) for call in calls]
        self.assertTrue(all(position >= 0 for position in positions), suite)
        self.assertEqual(len(set(positions)), len(calls), suite)
        self.assertEqual(positions, sorted(positions), suite)

    def test_first_frame_clears_only_camera_session_errors(self):
        policy_path = ROOT / "Apple/Sources/Core/MetaWearablesDiagnosticErrorPolicy.swift"
        self.assertTrue(policy_path.exists(), "Camera-error clearing needs an explicit production policy.")
        policy = policy_path.read_text(encoding="utf-8")
        self.assertIn("case cameraStream", policy)
        self.assertIn("case cameraSession", policy)
        self.assertIn("case voiceInvocation", policy)
        self.assertIn("case configuration", policy)
        self.assertIn("var isClearedByCameraFrame", policy)

        publish_frame = self.controller.split(
            "private func publishFrame(_ data: Data, generation: UInt64)", 1
        )[1].split("private func handleUnexpectedSessionStop", 1)[0]
        self.assertIn("clearRecoveredCameraError()", publish_frame)
        self.assertNotIn("lastError = nil", publish_frame)
        clear_error = self.controller.split("private func clearRecoveredCameraError()", 1)[1].split(
            "private func handleUnexpectedSessionStop", 1
        )[0]
        self.assertIn("lastErrorSource?.isClearedByCameraFrame", clear_error)
        self.assertIn("recordError(message, source: .voiceInvocation)", self.controller)
        self.assertIn("recordError(error.localizedDescription, source: .cameraStream)", self.controller)
        self.assertIn("recordError(error.localizedDescription, source: .cameraSession)", self.controller)
