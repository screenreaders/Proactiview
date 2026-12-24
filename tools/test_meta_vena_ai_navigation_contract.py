#!/usr/bin/env python3
"""Static source contracts for the Proactiview Meta / Vena AI UI."""

from pathlib import Path
import re
import unittest
import xml.etree.ElementTree as ET


ROOT = Path(__file__).resolve().parents[1]


class MetaVenaAiNavigationContractTests(unittest.TestCase):
    def test_android_meta_variant_is_branded_without_changing_standard(self) -> None:
        standard = (ROOT / "app/src/main/res/values/strings.xml").read_text(encoding="utf-8")
        meta = (ROOT / "app/src/meta/res/values/strings.xml").read_text(encoding="utf-8")
        gradle = (ROOT / "app/build.gradle").read_text(encoding="utf-8")

        self.assertIn('<string name="app_name" translatable="false">Vena AI</string>', standard)
        self.assertIn('<string name="app_name" translatable="false">Vena AI</string>', meta)
        self.assertNotIn("app_full_name", meta)

        self.assertIn("resValue('bool', 'is_meta_variant', 'true')", gradle)
        self.assertNotIn("applicationIdSuffix", gradle)
        self.assertIn("applicationId = 'info.screenreaders.vena'", gradle)
        self.assertIn('versionName = "${appVersion}+build.${buildNumber}"', gradle)
        self.assertNotIn("versionNameSuffix", gradle)
        self.assertIn("buildNumber=", (ROOT / "version.properties").read_text(encoding="utf-8"))

    def test_android_meta_home_keeps_history_favorites_and_help(self) -> None:
        source = (ROOT / "app/src/main/java/pl/proactivelive/app/MainActivity.java").read_text(encoding="utf-8")
        home = source.split("private void showHome(int message)", 1)[1].split("private void addUpdateButton", 1)[0]

        self.assertIn("HistoryRecordingPolicy.showNavigation(historyRecordingEnabled())", home)
        self.assertIn("R.string.history", home)
        self.assertIn("R.string.favorites", home)
        self.assertNotIn("this::showAuthors", home)
        self.assertNotIn("R.string.authors", home)
        self.assertTrue("addMetaPrimaryNavigation" in source,
                        "Android Meta must render the primary two-tab navigation.")
        self.assertTrue("Screen.SETTINGS" in source.split("addMetaPrimaryNavigation", 1)[1],
                        "The Settings tab must lead to the existing settings screen.")

    def test_android_settings_contains_help_diagnostics_and_release_notes(self) -> None:
        source = (ROOT / "app/src/main/java/pl/proactivelive/app/MainActivity.java").read_text(encoding="utf-8")
        settings = source.split("private void showSettings(", 1)[1].split("private void showLocalTtsCatalog(", 1)[0]
        home = source.split("private void showHome(int message)", 1)[1].split("private void addUpdateButton", 1)[0]

        self.assertNotIn("this::showHelp", home)
        self.assertNotIn("this::showDiagnostics", home)
        self.assertIn("this::showHelp", settings)
        self.assertIn("this::showDiagnostics", settings)
        self.assertIn("showWhatsNew(false)", settings)

    def test_vena_ai_home_card_uses_requested_copy_on_both_platforms(self) -> None:
        title = "Virtual Eyes, Narration & Assistance"
        polish_description = "Poznaj swojego osobistego asystenta wzroku – rozpocznij rozmowę i odkrywaj świat z jego pomocą."
        english_description = "Meet your personal vision assistant — start a conversation and discover the world with its help."
        android = (ROOT / "app/src/main/java/pl/proactivelive/app/MainActivity.java").read_text(encoding="utf-8")
        android_home = android.split("private LinearLayout homeHeading()", 1)[1].split("private void pinActions", 1)[0]
        android_home_normalized = " ".join(android_home.split())
        apple = (ROOT / "Apple/Sources/App/RootView.swift").read_text(encoding="utf-8")
        self.assertIn("isMetaVariant() ? R.string.model_name_meta : R.string.model_name", android_home_normalized)
        self.assertIn("isMetaVariant() ? R.string.home_description_meta : R.string.home_description", android_home_normalized)
        self.assertIn('isMetaVariant ? L("home.meta.subtitle") : L("home.subtitle")', apple)
        self.assertIn('isMetaVariant ? L("home.meta.description") : L("home.description")', apple)

        def android_strings(path: str) -> dict[str, str]:
            root = ET.parse(ROOT / path).getroot()
            return {item.attrib["name"]: item.text or "" for item in root.findall("string")}

        default_android = android_strings("app/src/main/res/values/strings.xml")
        polish_android = android_strings("app/src/main/res/values-pl/strings.xml")
        self.assertEqual(default_android["model_name_meta"], title)
        self.assertEqual(default_android["home_description_meta"], english_description)
        self.assertEqual(polish_android["home_description_meta"], polish_description)
        self.assertEqual(default_android["model_name"], "Gemini 4 Live")
        self.assertEqual(polish_android["home_description"], "Rozmawiaj z Gemini i słuchaj opisów istotnych zmian w obrazie z kamery.")

        def apple_string(path: str, key: str) -> str:
            source = (ROOT / path).read_text(encoding="utf-8")
            match = re.search(r'^"' + re.escape(key) + r'"\s*=\s*"([^"]*)";\s*$', source, re.MULTILINE)
            if match is None:
                self.fail(f"Missing {key} in {path}")
            return match.group(1)

        self.assertEqual(apple_string("Apple/Resources/en.lproj/Localizable.strings", "home.meta.subtitle"), title)
        self.assertEqual(apple_string("Apple/Resources/en.lproj/Localizable.strings", "home.meta.description"), english_description)
        self.assertEqual(apple_string("Apple/Resources/pl.lproj/Localizable.strings", "home.meta.subtitle"), title)
        self.assertEqual(apple_string("Apple/Resources/pl.lproj/Localizable.strings", "home.meta.description"), polish_description)

    def test_android_new_vena_ai_strings_exist_in_every_packaged_locale(self) -> None:
        locale_dirs = (
            "values", "values-ar", "values-b+zh+Hans", "values-bn", "values-de",
            "values-es", "values-fr", "values-hi", "values-in", "values-ja",
            "values-pl", "values-pt", "values-ru", "values-ur",
        )
        required = ("home_description_meta", "settings_greeting", "settings_greeting_default")
        for locale_dir in locale_dirs:
            path = ROOT / "app/src/main/res" / locale_dir / "strings.xml"
            entries = ET.parse(path).getroot().findall("string")
            translations = {entry.attrib["name"]: (entry.text or "").strip() for entry in entries}
            with self.subTest(locale=locale_dir):
                self.assertTrue(all(translations.get(key) for key in required),
                                f"Missing or empty Vena AI strings in {locale_dir}")

    def test_android_authors_and_diagnostics_are_independent_screens(self) -> None:
        android = (ROOT / "app/src/main/java/pl/proactivelive/app/MainActivity.java").read_text(encoding="utf-8")

        for token in ("private void showAuthors()", "private void showDiagnostics()",
                      "Screen.AUTHORS", "Screen.DIAGNOSTICS"):
            self.assertTrue(token in android, "Android screen contract missing " + token)
        bodies = {}
        for method, screen in (("showAuthors", "AUTHORS"), ("showDiagnostics", "DIAGNOSTICS")):
            body = android.split("private void " + method + "()", 1)[1].split("\n    private void ", 1)[0]
            self.assertIn("screen(Screen." + screen, body,
                          "Android " + method + " must render an independent screen.")
            bodies[method] = body
        self.assertIn("R.string.author_vena_story", bodies["showAuthors"])
        self.assertNotIn("authorContact()", bodies["showAuthors"])
        self.assertNotIn("Kazimierz Parzych", bodies["showAuthors"])
        diagnostics = bodies["showDiagnostics"]
        for token in ("hasPermission(Manifest.permission.CAMERA)",
                      "hasPermission(Manifest.permission.RECORD_AUDIO)",
                      "keys.hasKey()", "runMetaConnectionDiagnostic", "diagnostics_connection_not_run"):
            self.assertIn(token, diagnostics, "Android diagnostics must report " + token)

    def test_android_report_has_explicit_allowlist_and_clipboard_action(self) -> None:
        source = (ROOT / "app/src/main/java/pl/proactivelive/app/MainActivity.java").read_text(encoding="utf-8")
        report = source.split("private String buildDiagnosticsReport()", 1)[1].split("private void addMetaPrimaryNavigation", 1)[0]
        self.assertIn("diagnosticsCameraSummary(media, liveCallSeen)", report)
        self.assertIn("diagnosticsMicrophoneSummary(media, liveCallSeen)", report)
        self.assertIn("keys.hasKey()", report)
        self.assertIn("diagnostics_connection_not_run", report)
        self.assertIn("metaDiagnosticResult", report)
        self.assertIn("System.currentTimeMillis()", report)
        for forbidden in ("keys.read", "keys.get", "transcript", "getPrimaryClip", "error.getMessage", "getAll()"):
            self.assertNotIn(forbidden, report)
        copy = source.split("private void copyDiagnosticsReport()", 1)[1].split("private String buildDiagnosticsReport()", 1)[0]
        self.assertIn("clipboard.setPrimaryClip(ClipData.newPlainText", copy)
        self.assertIn("buildDiagnosticsReport()", copy)
        self.assertIn("diagnostics_report_copied", copy)

    def test_meta_stream_source_rates_and_gemini_publish_limit_are_distinct(self):
        android = (ROOT / "meta-wearables/src/main/java/pl/screenreaders/metawearables/MetaWearablesController.kt").read_text(encoding="utf-8")
        ios = (ROOT / "Apple/Sources/Services/MetaWearablesController.swift").read_text(encoding="utf-8")
        phone_camera = (ROOT / "Apple/Sources/Services/LiveCameraController.swift").read_text(encoding="utf-8")
        transport = (ROOT / "Apple/Sources/Services/GeminiLiveTransport.swift").read_text(encoding="utf-8")
        policy = (ROOT / "Apple/Sources/Core/GeminiLiveFrameRatePolicy.swift").read_text(encoding="utf-8")
        self.assertIn("frameRate = 2", android)
        self.assertIn("frameRate: 2", ios)
        self.assertIn("FRAME_INTERVAL_MS = 1_000L", android)
        self.assertIn("GeminiLiveFrameRatePolicy.canPublish(", ios)
        self.assertIn("GeminiLiveFrameRatePolicy.canPublish(", phone_camera)
        self.assertIn("GeminiLiveFrameRatePolicy.canPublish(", transport)
        self.assertIn("maximumFramesPerSecond = Int(vena_live_frame_rate_maximum_fps())", policy)
        shared_policy = (ROOT / "core/live/vena_live_frame_rate_policy.c").read_text(encoding="utf-8")
        self.assertIn("return UINT32_C(1)", shared_policy)

    def test_android_dat_session_and_stream_errors_are_observed_before_start(self):
        android = (ROOT / "meta-wearables/src/main/java/pl/screenreaders/metawearables/MetaWearablesController.kt").read_text(encoding="utf-8")
        session_start = android.index("activeSession.start()")
        self.assertNotIn("sessionErrorsOverride", android)
        self.assertLess(android.index("activeSession.errors.collect"), session_start)
        self.assertLess(android.index("activeSession.state.collect"), session_start)
        stream_start = android.index("stream.start()", session_start)
        self.assertLess(android.index("stream.state.collect", session_start), stream_start)
        self.assertLess(android.index("stream.errorStream.collect", session_start), stream_start)
        self.assertLess(android.index("stream.videoStream.collect", session_start), stream_start)
        self.assertIn("stoppingSession.state.first { it == DeviceSessionState.STOPPED }", android)
        self.assertIn("CameraDiagnosticStage.SESSION_PAUSED", android)
        self.assertIn("CameraDiagnosticStage.STREAM_PAUSED", android)

    def test_ios_dat_session_and_stream_publishers_are_observed_before_start(self):
        ios = (ROOT / "Apple/Sources/Services/MetaWearablesController.swift").read_text(encoding="utf-8")
        session_error = ios.index("session.errorStream()")
        session_start = ios.index("try session.start()", session_error)
        self.assertLess(session_error, session_start)
        stream_state = ios.index("camera.stream.statePublisher.listen")
        stream_error = ios.index("camera.stream.errorPublisher.listen")
        stream_frame = ios.index("camera.stream.videoFramePublisher.listen")
        stream_start = ios.index("camera.stream.start()")
        self.assertLess(stream_state, stream_start)
        self.assertLess(stream_error, stream_start)
        self.assertLess(stream_frame, stream_start)
        self.assertIn("case .paused", ios[stream_state:stream_start])
        self.assertIn("case .streaming", ios[stream_state:stream_start])
        self.assertIn("lastConnectionDiagnosticStage = .sessionPaused", ios)
        self.assertIn("lastConnectionDiagnosticStage = .streamPaused", ios)

    def test_android_meta_diagnostic_report_contains_only_closed_stage_codes(self) -> None:
        android_policy = (ROOT / "meta-wearables/src/main/java/pl/screenreaders/metawearables/MetaConnectionDiagnosticPolicy.kt").read_text(encoding="utf-8")
        apple_policy = (ROOT / "Apple/Sources/Core/MetaConnectionDiagnosticPolicy.swift").read_text(encoding="utf-8")
        integration = (ROOT / "app/src/main/java/pl/proactivelive/app/WearablesIntegration.java").read_text(encoding="utf-8")
        meta_integration = (ROOT / "app/src/meta/java/pl/proactivelive/app/WearablesIntegrationFactory.java").read_text(encoding="utf-8")
        android = (ROOT / "app/src/main/java/pl/proactivelive/app/MainActivity.java").read_text(encoding="utf-8")
        meta_controller = (ROOT / "meta-wearables/src/main/java/pl/screenreaders/metawearables/MetaWearablesController.kt").read_text(encoding="utf-8")
        ios_controller = (ROOT / "Apple/Sources/Services/MetaWearablesController.swift").read_text(encoding="utf-8")
        app_model = (ROOT / "Apple/Sources/App/AppModel.swift").read_text(encoding="utf-8")

        expected = (
            "glasses_app_update_required", "not_run", "sdk_initialization", "app_registration", "device_monitoring",
            "device_connection", "camera_permission_check", "camera_permission_denied",
            "session_create", "session_start", "session_paused", "camera_capability", "stream_start",
            "stream_paused", "stream_failure", "first_frame", "frame_decode", "session_stop",
            "complete", "busy", "unavailable",
        )
        self.assertEqual(set(expected), set(re.findall(r'"([a-z_]+)"', android_policy.split("internal object MetaConnectionDiagnosticPolicy", 1)[0])))
        apple_codes = set(re.findall(r'= "([a-z_]+)"', apple_policy.split("enum MetaConnectionDiagnosticPolicy", 1)[0]))
        self.assertEqual(set(expected) | {"glasses_app_update_required"}, apple_codes)
        self.assertIn("lastConnectionDiagnosticStageCode", integration)
        self.assertIn("controller.lastConnectionDiagnosticStageCode()", meta_integration)
        self.assertIn("integration.lastConnectionDiagnosticStageCode()", android)
        report = android.split("static void appendMetaDiagnosticReport(StringBuilder report, WearablesIntegration integration)", 1)[1].split("private void addMetaPrimaryNavigation()", 1)[0]
        stage_line = report.index('report.append("\\nMeta DAT diagnostic stage code: ")')
        self.assertGreater(stage_line, 0)
        self.assertEqual(report.count("integration.lastConnectionDiagnosticStageCode()"), 1)
        error_callback_start = meta_controller.index("override fun onError(message: String)")
        error_callback = meta_controller[error_callback_start:error_callback_start + 800]
        self.assertIn("STREAM_FAILURE", error_callback)
        self.assertIn("frame.isCompressed || frame.isCodecConfig", meta_controller)
        camera_start = meta_controller.split("private fun startCamera(", 1)[1]
        self.assertLess(
            camera_start.index("setState(State.STREAMING)"),
            camera_start.index("diagnosticRun.record(CameraDiagnosticStage.FIRST_FRAME)"),
        )
        self.assertIn("lastConnectionDiagnosticStage = .", ios_controller)
        self.assertIn("lastConnectionDiagnosticStage = .sdkInitialization", ios_controller)
        self.assertIn("metaWearables.lastConnectionDiagnosticStageCode", app_model)
        self.assertIn('let metaFrames = "; Meta DAT stage code=not_applicable"', app_model)
        self.assertNotIn("error.localizedDescription", app_model.split("func diagnosticLogText()", 1)[1].split("private func diagnostic(", 1)[0])

    def test_android_camera_callbacks_are_bound_to_the_current_epoch(self):
        controller = (ROOT / "meta-wearables/src/main/java/pl/screenreaders/metawearables/MetaWearablesController.kt").read_text(encoding="utf-8")
        start = controller.split("private fun startCamera(", 1)[1].split("fun stopCamera()", 1)[0]
        stop = controller.split("private fun stopCameraInternal(", 1)[1].split("override fun close()", 1)[0]

        busy_check = start.index("if (streamJob?.isCompleted == false || session != null || camera != null)")
        listener_assignment = start.index("this.listener = listener")
        self.assertLess(busy_check, listener_assignment)
        self.assertIn("val callbackEpoch = cameraCallbackEpoch.begin()", start)
        session_publish = start.index("val sessionPublished = cameraCallbackEpoch.publishIfCurrent(callbackEpoch)")
        self.assertLess(start.index("sessionToStop = activeSession"), session_publish)
        self.assertLess(session_publish, start.index("session = activeSession"))
        self.assertIn("if (!sessionPublished) return@launch", start)
        self.assertIn("stoppingSession.stop()", start)
        camera_publish = start.index("val cameraPublished = cameraCallbackEpoch.publishIfCurrent(callbackEpoch)")
        self.assertLess(start.index("cameraToClose = activeCamera"), camera_publish)
        self.assertLess(camera_publish, start.index("camera = activeCamera"))
        self.assertIn("if (!cameraPublished) return@launch", start)
        self.assertIn("scope.launch(start = CoroutineStart.LAZY)", start)
        self.assertIn("streamJob = newStreamJob", start)
        self.assertIn("newStreamJob.start()", start)
        self.assertIn("val ownsSharedLifecycle = CameraStreamLifecyclePolicy.isCurrentOwner(streamJobOwner, streamJob)", start)
        self.assertIn('if (ownsSharedLifecycle) notifyError("Meta device session did not confirm stop.")', start)
        self.assertIn("diagnosticRun.recordSessionFailure(code)", start)
        self.assertIn("cameraCallbackEpoch.isCurrent(callbackEpoch) || session !== activeSession", start)
        self.assertIn("cameraCallbackEpoch.isCurrent(callbackEpoch) || camera !== activeCamera", start)
        self.assertLess(stop.index("cameraCallbackEpoch.invalidate()"), stop.index("val job = streamJob"))
        self.assertIn("if (job == null || job.isCompleted)", stop)
        self.assertNotIn("streamJob = null", stop)
        self.assertGreaterEqual(controller.count("sessionStartFailure.settledFailureCode("), 2)
        self.assertLess(
            start.index("sessionStopClassification.await()"),
            start.index("sessionStateJob?.cancel()"),
        )

    def test_unstarted_stream_completion_is_atomic_with_new_stream_start(self) -> None:
        controller = (ROOT / "meta-wearables/src/main/java/pl/screenreaders/metawearables/MetaWearablesController.kt").read_text(encoding="utf-8")
        stop = controller.split("private fun stopCameraInternal(", 1)[1].split("override fun close()", 1)[0]
        completion = controller.split("newStreamJob.invokeOnCompletion", 1)[1].split("fun stopCamera()", 1)[0]
        helper_marker = "@Synchronized\n    private fun finishUnstartedStreamIfCurrent("
        self.assertIn("streamStopRequestForCurrentJob?.set(true)", stop)
        self.assertLess(stop.index("streamStopRequestForCurrentJob?.set(true)"), stop.index("job.cancel()"))
        self.assertIn("finishUnstartedStreamIfCurrent(", completion)
        self.assertIn(helper_marker, controller)
        helper = controller.split(helper_marker, 1)[1].split("fun stopCamera()", 1)[0]
        self.assertIn("canCompleteUnstartedStream(", helper)
        self.assertIn("state == State.STOPPING", helper)
        self.assertIn("session == null && camera == null", helper)
        self.assertIn("setState(State.STOPPED)", helper)

    def test_diagnostics_localizations_are_complete_and_preserve_arguments(self) -> None:
        import re
        import xml.etree.ElementTree as ET
        resources = ROOT / "app/src/main/res"
        base = {node.attrib["name"]: node.text or "" for node in ET.parse(resources / "values/information.xml").getroot()
                if node.attrib.get("name", "").startswith("diagnostics_")}
        base.update({node.attrib["name"]: node.text or "" for node in ET.parse(resources / "values/diagnostics_export.xml").getroot()})
        fallback_only = {
            "diagnostics_run_gemini_test", "diagnostics_gemini_test_running",
            "diagnostics_gemini_test_no_key", "diagnostics_gemini_test_success",
            "diagnostics_gemini_test_failed", "diagnostics_report_heading",
        }
        base = {name: value for name, value in base.items() if name not in fallback_only}
        locales = sorted(resources.glob("values-*/information.xml"))
        self.assertEqual(len(locales), 13)
        for path in locales:
            values = {}
            for file in path.parent.glob("*.xml"):
                for node in ET.parse(file).getroot():
                    if node.tag == "string":
                        name = node.attrib["name"]
                        self.assertNotIn(name, values, str(file))
                        values[name] = node.text or ""
            for name, value in base.items():
                self.assertIn(name, values, str(path))
                self.assertEqual(re.findall(r"%\d+\$[sd]", value), re.findall(r"%\d+\$[sd]", values[name]), (str(path), name))
            for name in ("key_show", "key_hide"):
                self.assertIn(name, values, str(path))
        apple_paths = sorted((ROOT / "Apple/Resources").glob("*.lproj/Localizable.strings"))
        self.assertEqual(len(apple_paths), 14)
        expected = None
        for path in apple_paths:
            entries = re.findall(r'^"([^"\n]+)"\s*=\s*"(?:\\.|[^"\\])*";\s*$', path.read_text(encoding="utf-8"), re.M)
            self.assertEqual(len(entries), len(set(entries)), str(path))
            keys = {key for key in entries if key.startswith("diagnostics.") or key in (
                "settings.api_key_show", "settings.api_key_hide", "settings.api_key_show_hint", "settings.api_key_hide_hint",
                "settings.api_keys_count", "settings.api_keys_validation_note", "settings.api_keys_import",
                "settings.api_keys_save", "settings.api_keys_testing", "settings.api_keys_saved")}
            self.assertEqual(len(keys), 48, str(path))
            if expected is None:
                expected = keys
            self.assertEqual(keys, expected, str(path))
        voice_error_keys = (
            "settings.voice_preview_error",
            "settings.voice_preview_payment_required",
            "settings.voice_preview_http_error",
        )
        for path in apple_paths:
            text = path.read_text(encoding="utf-8")
            for key in voice_error_keys:
                line = next((line for line in text.splitlines() if line.startswith(f'"{key}"')), None)
                self.assertIsNotNone(line, (str(path), key))
                if line is None:
                    continue
                self.assertEqual(line.count("%d"), 1 if key == "settings.voice_preview_http_error" else 0,
                                 (str(path), key))
            detail_key = "settings.meta_connection_test_detail"
            detail_line = next((line for line in text.splitlines() if line.startswith(f'"{detail_key}"')), None)
            self.assertIsNotNone(detail_line, (str(path), detail_key))
            if detail_line is not None:
                self.assertEqual(detail_line.count("%@"), 2, (str(path), detail_key))

    def test_android_meta_camera_consent_refreshes_from_dat_on_resume_and_report(self) -> None:
        android = (ROOT / "app/src/main/java/pl/proactivelive/app/MainActivity.java").read_text(encoding="utf-8")
        integration = (ROOT / "app/src/main/java/pl/proactivelive/app/WearablesIntegration.java").read_text(encoding="utf-8")
        controller = (ROOT / "meta-wearables/src/main/java/pl/screenreaders/metawearables/MetaWearablesController.kt").read_text(encoding="utf-8")
        self.assertIn("checkCameraPermissionStatus", integration)
        self.assertIn("Wearables.checkPermissionStatus(Permission.CAMERA)", controller)
        self.assertIn("if (screen == Screen.DIAGNOSTICS) {", android)
        self.assertIn("invalidateCompletedGeminiDiagnostic();", android)
        self.assertIn("refreshMetaCameraPermissionStatus();", android)
        resume = android.split("protected void onPostResume()", 1)[1].split("private void checkForUpdate()", 1)[0]
        self.assertIn("if (screen == Screen.DIAGNOSTICS)", resume)
        self.assertIn("refreshMetaCameraPermissionStatus()", resume)
        copy = android.split("private void copyDiagnosticsReport()", 1)[1].split("private void copyDiagnosticsReportToClipboard", 1)[0]
        self.assertIn("integration.checkCameraPermissionStatus", copy)
        self.assertIn("metaCameraPermissionStatus == null", android)
        self.assertNotIn("preferences.getBoolean(WearablesIntegration.META_CAMERA_PERMISSION_PREFERENCE, false)",
                         android.split("private String buildDiagnosticsReport()", 1)[1].split("private void addMetaPrimaryNavigation", 1)[0])

    def test_android_registration_change_invalidates_pending_dat_permission_reads(self) -> None:
        android = (ROOT / "app/src/main/java/pl/proactivelive/app/MainActivity.java").read_text(encoding="utf-8")
        registration = android.split("private void onMetaRegistrationStateChanged(", 1)[1].split(
            "private int registrationStateText", 1)[0]
        clear = registration.split("if (MetaRegistrationPolicy.shouldClearCameraPermission(next))", 1)[1].split(
            "refreshMetaUnregistrationButton()", 1)[0]
        self.assertIn("++metaCameraPermissionCheckGeneration", clear,
                      "A registration transition that clears consent must invalidate older DAT callbacks.")

        report_copy = android.split("private void copyDiagnosticsReport()", 1)[1].split(
            "private void copyDiagnosticsReportToClipboard", 1)[0]
        callback = report_copy.split("integration.checkCameraPermissionStatus", 1)[1]
        self.assertIn("metaCameraPermissionStatus = granted", callback,
                      "A current null DAT response must replace a previously cached status in the report.")

    def test_ios_author_link_is_removed_and_support_pages_are_in_settings(self) -> None:
        ios = (ROOT / "Apple/Sources/App/RootView.swift").read_text(encoding="utf-8")
        home = ios.split("private var homeList", 1)[1].split(".navigationTitle(\"\")", 1)[0]
        settings = ios.split("private struct SettingsView: View", 1)[1].split("private struct CallView: View", 1)[0]

        for token in ("AuthorsView()", 'accessibilityIdentifier("home.authors")',
                      'accessibilityIdentifier("home.help")', 'accessibilityIdentifier("home.diagnostics")',
                      'accessibilityIdentifier("home.whats-new")'):
            self.assertNotIn(token, home, "The Vena AI home card must not expose " + token)
        for token in ("HelpView()", "DiagnosticsView()", 'accessibilityIdentifier("settings.help")',
                      'accessibilityIdentifier("settings.diagnostics")', 'accessibilityIdentifier("settings.whats-new")'):
            self.assertIn(token, settings, "Settings must expose " + token)

    def test_ios_meta_variant_has_two_tabs_and_existing_history_gating(self) -> None:
        source = (ROOT / "Apple/Sources/App/RootView.swift").read_text(encoding="utf-8")
        required = (
            "isMetaVariant",
            "TabView",
            'accessibilityIdentifier("settings.help")',
            'accessibilityIdentifier("settings.diagnostics")',
            'accessibilityIdentifier("settings.whats-new")',
            "HelpView()",
            "DiagnosticsView()",
            'accessibilityIdentifier("tab.settings")',
            "model.settings.conversationTranscriptionEnabled",
            "HistoryView(favoritesOnly: false)",
            "HistoryView(favoritesOnly: true)",
            "SettingsView()",
        )
        missing = [token for token in required if token not in source]
        self.assertEqual(missing, [], "iOS Meta navigation contract is incomplete: " + ", ".join(missing))

    def test_android_settings_hide_the_system_voice_catalog_button(self) -> None:
        source = (ROOT / "app/src/main/java/pl/proactivelive/app/MainActivity.java").read_text(encoding="utf-8")
        settings = source.split("private void showSettings(", 1)[1].split("private void showHelp(", 1)[0]

        self.assertNotIn("local_tts_catalog_installed_button", settings)

    def test_ios_settings_hides_system_voice_catalog_and_ends_with_about(self) -> None:
        source = (ROOT / "Apple/Sources/App/RootView.swift").read_text(encoding="utf-8")
        settings = source.split("private struct SettingsView: View", 1)[1].split("private struct CallView: View", 1)[0]
        body = settings.split("var body: some View", 1)[1].split(".id(localizationRevision)", 1)[0]

        self.assertNotIn("settings.local_tts_catalog", body)
        self.assertIn('DisclosureGroup("Gemini"', body)
        self.assertIn('Text("Kazimierz Parzych")', body)
        self.assertIn('L("settings.apple_version")', body)
        self.assertEqual(body.rfind("Section("), body.rfind('Section(L("settings.about_section"))'))

    def test_ios_settings_does_not_render_the_system_tts_voice_catalog(self) -> None:
        source = (ROOT / "Apple/Sources/App/RootView.swift").read_text(encoding="utf-8")
        settings = source.split("private struct SettingsView: View", 1)[1].split("private struct CallView: View", 1)[0]
        body = settings.split("var body: some View", 1)[1].split(".id(localizationRevision)", 1)[0]

        self.assertNotIn('L("settings.local_tts_voice")', body)
        self.assertNotIn("localSystemTtsVoicesForSelectedLanguage", body)
        self.assertNotIn("AVSpeechSynthesisVoice.speechVoices()", settings)

    def test_ios_models_menu_groups_gemini_options_and_billing(self) -> None:
        source = (ROOT / "Apple/Sources/App/RootView.swift").read_text(encoding="utf-8")
        settings = source.split("private struct SettingsView: View", 1)[1].split("private struct CallView: View", 1)[0]
        body = settings.split("var body: some View", 1)[1].split(".id(localizationRevision)", 1)[0]
        models = body.split('Section(L("settings.api_section")) {', 1)[1].split(
            'Section(L("settings.conversation_section")) {', 1
        )[0]

        self.assertIn('DisclosureGroup("Gemini",', models)
        self.assertIn('accessibilityIdentifier("settings.gemini-section")', models)
        gemini = models.split('DisclosureGroup("Gemini",', 1)[1]
        self.assertIn('Link(L("settings.billing")', gemini)
        self.assertIn('accessibilityIdentifier("settings.billing")', gemini)
        self.assertNotIn('Section {\n                Link(L("settings.billing")', body)

    def test_ios_diagnostics_offer_one_action_for_the_full_device_suite(self) -> None:
        root_view = (ROOT / "Apple/Sources/App/RootView.swift").read_text(encoding="utf-8")
        diagnostics = root_view.split("private struct DiagnosticsView: View", 1)[1].split("private struct CallView: View", 1)[0]
        app_model = (ROOT / "Apple/Sources/App/AppModel.swift").read_text(encoding="utf-8")
        ui_tests = (ROOT / "Apple/UITests/AccessibilityAuditTests.swift").read_text(encoding="utf-8")

        self.assertIn('accessibilityIdentifier("diagnostics.run-all-tests")', diagnostics)
        self.assertIn('accessibilityIdentifier("diagnostics.run-all-tests.status")', diagnostics)
        self.assertIn("runAllDeviceDiagnostics()", diagnostics)
        self.assertIn("runConnectionDiagnostic(", diagnostics)
        self.assertIn("func runAllDeviceDiagnostics()", app_model)
        self.assertIn("testRunAllDiagnosticsButtonExecutesAllChecks", ui_tests)

    def test_ios_system_instruction_is_hidden_and_toggle_controls_sending(self) -> None:
        source = (ROOT / "Apple/Sources/App/RootView.swift").read_text(encoding="utf-8")
        settings = source.split("private struct SettingsView: View", 1)[1].split("private struct CallView: View", 1)[0]
        body = settings.split("var body: some View", 1)[1].split(".id(localizationRevision)", 1)[0]
        app_settings = (ROOT / "Apple/Sources/Core/AppSettings.swift").read_text(encoding="utf-8")
        app_model = (ROOT / "Apple/Sources/App/AppModel.swift").read_text(encoding="utf-8")

        self.assertIn('Toggle(L("settings.system_instruction"), isOn: $draft.systemInstructionEnabled)', body)
        self.assertNotIn("TextEditor(text: $draft.systemInstruction)", body)
        self.assertNotIn('L("settings.reset_instruction")', body)
        self.assertIn("systemInstructionEnabled", app_settings)
        self.assertIn("settings.systemInstructionEnabled", app_model)
        protocol = (ROOT / "Apple/Sources/Services/GeminiLiveProtocol.swift").read_text(encoding="utf-8")
        self.assertIn(
            "if !instruction.isEmpty {",
            protocol,
            "The disabled toggle must omit systemInstruction, including feature-specific additions.",
        )
        self.assertIn('setup["systemInstruction"] = ["parts": [["text": systemInstruction]]]', protocol)
        self.assertNotIn('"systemInstruction": ["parts": [["text": systemInstruction]]]', protocol)

    def test_apple_meta_display_name_and_configured_bundle_identity(self) -> None:
        project = (ROOT / "Apple/project.yml").read_text(encoding="utf-8")
        meta = project.split("  Proactiview-iOS-Meta:\n", 1)[1].split("\n  Proactiview-macOS:", 1)[0]
        self.assertIn("CFBundleDisplayName: Vena AI", meta)
        self.assertIn('PRODUCT_BUNDLE_IDENTIFIER: info.screenreaders.vena', meta)
        self.assertEqual(meta.count('PRODUCT_BUNDLE_IDENTIFIER: info.screenreaders.vena'), 2)
        self.assertNotIn("pl.proactivelive.app.meta", meta)
        self.assertIn("VenaMetaVariant: true", meta)
        self.assertIn("infoDictionary?[\"VenaMetaVariant\"] as? Bool", (ROOT / "Apple/Sources/App/RootView.swift").read_text(encoding="utf-8"))

    def test_api_key_is_masked_with_explicit_reveal_only_for_meta(self) -> None:
        android = (ROOT / "app/src/main/java/pl/proactivelive/app/MainActivity.java").read_text(encoding="utf-8")
        ios = (ROOT / "Apple/Sources/App/RootView.swift").read_text(encoding="utf-8")
        android_editor = android.split("private EditText keyEditor()", 1)[1].split("private void addKeyVisibilityControl", 1)[0]
        android_reveal = android.split("private void addKeyVisibilityControl", 1)[1].split("private void pinConversationShortcut", 1)[0]
        self.assertIn("if (isMetaVariant())", android_editor)
        self.assertIn("TYPE_TEXT_VARIATION_PASSWORD", android_editor)
        self.assertIn("if (!isMetaVariant()) return", android_reveal)
        self.assertIn("R.string.key_show", android_reveal)
        self.assertIn("R.string.key_hide", android_reveal)
        self.assertIn("SecureField(L(\"settings.api_key\"), text: $apiKey)", ios)
        self.assertIn("settings.api-key-reveal", ios)
        self.assertIn("private var shouldMaskAPIKey", ios)
        self.assertIn("infoDictionary?[\"VenaMetaVariant\"] as? Bool", ios)

    def test_ios_diagnostics_report_excludes_secrets_and_transcripts(self) -> None:
        ios = (ROOT / "Apple/Sources/App/RootView.swift").read_text(encoding="utf-8")
        app_model = (ROOT / "Apple/Sources/App/AppModel.swift").read_text(encoding="utf-8")
        report = app_model.split("func diagnosticLogText() -> String", 1)[1].split("private func diagnostic(", 1)[0]
        copy_action = ios.split("private func copyDiagnosticReport()", 1)[1].split("private struct CallView", 1)[0]
        self.assertIn("UIPasteboard.general.string = model.diagnosticLogText()", copy_action)
        self.assertIn("apiKeyConfigured", ios)
        self.assertNotIn("keyStore.read", report)
        self.assertNotIn("liveTranscript", report)
        self.assertNotIn("conversation.transcript", report)

    def test_key_and_transcription_storage_remain_protected(self) -> None:
        activity = (ROOT / "app/src/main/java/pl/proactivelive/app/MainActivity.java").read_text(encoding="utf-8")
        key_store = (ROOT / "app/src/main/java/pl/proactivelive/app/ApiKeyStore.java").read_text(encoding="utf-8")
        root_view = (ROOT / "Apple/Sources/App/RootView.swift").read_text(encoding="utf-8")
        key_section = activity.split("private void showSettings", 1)[1].split("private void", 1)[0]

        self.assertLess(
            key_section.index("R.string.settings_section_models"),
            key_section.index("keyEditor()"),
        )
        self.assertIn('"AndroidKeyStore"', key_store)
        self.assertTrue(
            'accessibilityIdentifier("settings.api-key")' in root_view,
            "The iOS API key field needs a stable accessibility identifier.",
        )
        self.assertIn("saveAPIKeys(from: Data(apiKey.utf8), appending: true)", root_view)
        self.assertIn("model.testAndSaveAPIKeys(from: data, appending: appending)", root_view)
        self.assertNotIn("keyStore.save(normalizedKey)", root_view)
        app_model = (ROOT / "Apple/Sources/App/AppModel.swift").read_text(encoding="utf-8")
        self.assertTrue(
            "TranscriptCapturePolicy.shouldCapture" in app_model,
            "The existing transcription capture policy must remain active.",
        )

    def test_ios_api_keys_are_prevalidated_before_storage_and_failover_is_scoped(self) -> None:
        key_store = (ROOT / "Apple/Sources/Services/APIKeyStore.swift").read_text(encoding="utf-8")
        parser = (ROOT / "Apple/Sources/Services/GeminiAPIKeyFileParser.swift").read_text(encoding="utf-8")
        failover = (ROOT / "Apple/Sources/Services/GeminiAPIKeyFailoverPolicy.swift").read_text(encoding="utf-8")
        shared_failover = (ROOT / "core/live/vena_live_api_key_failover_policy.c").read_text(encoding="utf-8")
        transport = (ROOT / "Apple/Sources/Services/GeminiLiveTransport.swift").read_text(encoding="utf-8")
        app_model = (ROOT / "Apple/Sources/App/AppModel.swift").read_text(encoding="utf-8")
        settings = (ROOT / "Apple/Sources/Core/AppSettings.swift").read_text(encoding="utf-8")
        root_view = (ROOT / "Apple/Sources/App/RootView.swift").read_text(encoding="utf-8")

        self.assertIn("func readAll()", key_store)
        self.assertIn("func replaceAll(", key_store)
        self.assertIn("func promote(", key_store)
        self.assertIn("enum GeminiAPIKeyFileParser", parser)
        self.assertIn("enum GeminiAPIKeyFailoverPolicy", failover)
        self.assertIn("vena_live_api_key_failover_decision", failover)
        self.assertIn("status_code != 402", shared_failover)
        self.assertIn("setup_complete != 0", shared_failover)
        self.assertIn("is_resuming != 0", shared_failover)
        self.assertIn("setupComplete", failover)
        self.assertIn("isResuming", failover)
        self.assertIn("func connect(apiKeys:", transport)
        self.assertIn("GeminiAPIKeyFailoverPolicy.shouldTryNextKey", transport)
        self.assertIn("func testAndSaveAPIKeys(from data:", app_model)
        validation = app_model.split("func testAndSaveAPIKeys(from data:", 1)[1].split("\n    func hasAPIKey", 1)[0]
        self.assertIn("GeminiAPIKeyFileParser.parse", validation)
        self.assertIn("fetchCommonModels(for: importedKeys)", validation)
        self.assertIn("fetchCommonModels(for: existingKeys)", validation)
        self.assertIn("existingModels.filter { importedModelIDs.contains($0.id) }", validation)
        self.assertIn("guard !commonModels.isEmpty", validation)
        self.assertLess(validation.index("fetchCommonModels(for: importedKeys)"),
                        validation.index("keyStore.replaceAllIfUnchanged"))
        self.assertIn("modelCatalogFetcher", app_model)
        self.assertIn("GeminiLiveModelCatalog.fetchModels(apiKey:", app_model)
        common_models = app_model.split("private func fetchCommonModels(for keys: [String])", 1)[1].split(
            "\n    private func applyLiveModels", 1
        )[0]
        self.assertIn("for key in keys", common_models)
        self.assertIn("fetchLiveModels(key)", common_models)
        self.assertIn("settings.api-key-list", root_view)
        self.assertIn("settings.api-keys-import", root_view)
        self.assertIn("settings.api-keys-save", root_view)
        self.assertIn("model.testAndSaveAPIKeys", root_view)
        self.assertIn("showsAPIKeyImporter", root_view)
        self.assertNotIn("saveAPIKeyIfNeeded", root_view)
        self.assertNotIn("apiKey", settings)

    def test_android_and_ios_use_the_existing_vena_logo_and_launcher_art(self) -> None:
        android_manifest = (ROOT / "app/src/main/AndroidManifest.xml").read_text(encoding="utf-8")
        android_about = (ROOT / "app/src/main/java/pl/proactivelive/app/MainActivity.java").read_text(encoding="utf-8")
        ios_view = (ROOT / "Apple/Sources/App/RootView.swift").read_text(encoding="utf-8")
        ios_icons = (ROOT / "Apple/Resources/Assets.xcassets/AppIcon.appiconset/Contents.json").read_text(encoding="utf-8")
        ios_logo = (ROOT / "Apple/Resources/Assets.xcassets/VenaLogo.imageset/Contents.json").read_text(encoding="utf-8")

        self.assertIn('android:icon="@mipmap/ic_launcher"', android_manifest)
        self.assertIn('android:roundIcon="@mipmap/ic_launcher_round"', android_manifest)
        self.assertIn("logo.setImageResource(R.drawable.vena_logo)", android_about)
        self.assertIn('Image("VenaLogo")', ios_view)
        android_call = android_about.split("private void showCall()", 1)[1].split("private List<CallOption>", 1)[0]
        ios_call = ios_view.split("private struct CallView: View", 1)[1].split("private func configureShakeDetector", 1)[0]
        self.assertIn("R.drawable.vena_logo", android_call)
        self.assertIn('Image("VenaLogo")', ios_call)
        self.assertIn('"filename" : "AppIcon-1024.png"', ios_icons)
        project = (ROOT / "Apple/project.yml").read_text(encoding="utf-8")
        self.assertIn("ASSETCATALOG_COMPILER_APPICON_NAME: AppIcon", project)
        self.assertIn('"filename": "vena-logo.png"', ios_logo)
        self.assertTrue((ROOT / "app/src/main/res/mipmap-anydpi/ic_launcher.xml").is_file())
        self.assertTrue((ROOT / "app/src/main/res/drawable-nodpi/vena_logo.png").is_file())
        self.assertTrue((ROOT / "Apple/Resources/Assets.xcassets/AppIcon.appiconset/AppIcon-1024.png").is_file())
        self.assertTrue((ROOT / "app/src/main/assets/licenses/vena_branding.txt").is_file())
        self.assertTrue((ROOT / "Apple/Resources/Licenses/vena_branding.txt").is_file())
        for density in ("mdpi", "hdpi", "xhdpi", "xxhdpi", "xxxhdpi"):
            self.assertTrue((ROOT / f"app/src/main/res/mipmap-{density}/ic_launcher_foreground.png").is_file())
            self.assertTrue((ROOT / f"app/src/main/res/mipmap-{density}/ic_launcher_monochrome.png").is_file())

    def test_ios_greeting_is_sent_once_after_new_live_setup(self) -> None:
        settings = (ROOT / "Apple/Sources/Core/AppSettings.swift").read_text(encoding="utf-8")
        app_model = (ROOT / "Apple/Sources/App/AppModel.swift").read_text(encoding="utf-8")
        view = (ROOT / "Apple/Sources/App/RootView.swift").read_text(encoding="utf-8")
        protocol = (ROOT / "Apple/Sources/Services/GeminiLiveProtocol.swift").read_text(encoding="utf-8")
        transport = (ROOT / "Apple/Sources/Services/GeminiLiveTransport.swift").read_text(encoding="utf-8")

        requirements = (
            ("var greeting:", settings, "settings model must store the greeting"),
            ('TextField(L("settings.greeting"), text: $draft.greeting', view, "greeting field must be editable"),
            ("greeting: settings.greeting", app_model, "call setup must receive the saved greeting"),
            ("initialGreetingMessage()", protocol, "protocol must encode the initial greeting"),
            ("greetingDispatch.claim", transport, "transport must claim the greeting once"),
            ("if message.setupComplete", transport, "greeting must wait for setup completion"),
        )
        for token, source, message in requirements:
            self.assertTrue(token in source, message)

    def test_ios_live_transport_resets_greeting_state_and_sends_history_once(self) -> None:
        transport = (ROOT / "Apple/Sources/Services/GeminiLiveTransport.swift").read_text(encoding="utf-8")
        connect = transport.split(
            "func connect(apiKeys: [String], configuration: GeminiLiveConfiguration) async throws {", 1
        )[1].split("\n    func currentAPIKeyIndex()", 1)[0]
        handler = transport.split("private func handle(_ message: GeminiServerMessage) async throws {", 1)[1].split(
            "\n    private func resumeSession()", 1
        )[0]

        self.assertIn("greetingDispatch.resetForNewConnection()", connect)
        self.assertNotIn("seededHistory", transport, "The initial history and greeting must not be sent twice.")
        self.assertEqual(handler.count("initialGreetingMessage()"), 1)
        self.assertNotIn("historyMessage()", handler)

    def test_ios_live_model_catalog_is_displayed_and_drives_setup_model(self) -> None:
        settings = (ROOT / "Apple/Sources/Core/AppSettings.swift").read_text(encoding="utf-8")
        app_model = (ROOT / "Apple/Sources/App/AppModel.swift").read_text(encoding="utf-8")
        view = (ROOT / "Apple/Sources/App/RootView.swift").read_text(encoding="utf-8")
        protocol = (ROOT / "Apple/Sources/Services/GeminiLiveProtocol.swift").read_text(encoding="utf-8")
        catalog = (ROOT / "Apple/Sources/Services/GeminiLiveModelCatalog.swift").read_text(encoding="utf-8")

        requirements = (
            ("var liveModelName:", settings, "settings must persist a selected Live model"),
            ("func refreshLiveModels() async", app_model, "AppModel must fetch models for the current key"),
            ('Picker(L("settings.live_model"), selection: $draft.liveModelName)', view, "settings must present the fetched model list"),
            ("modelName: settings.liveModelName", app_model, "call setup must use the selected model"),
            ('"model": "models/\\(modelName)"', protocol, "setup must serialize the selected model ID"),
            ('"bidiGenerateContent"', catalog, "catalog must filter Live-capable models"),
        )
        for token, source, message in requirements:
            self.assertTrue(token in source, message)

    def test_ios_settings_use_shortcuts_and_integrations_sections(self) -> None:
        view = (ROOT / "Apple/Sources/App/RootView.swift").read_text(encoding="utf-8")
        self.assertIn('Section(L("settings.shortcuts_section"))', view)
        self.assertIn('Section(L("settings.integrations_section"))', view)


if __name__ == "__main__":
    unittest.main()
