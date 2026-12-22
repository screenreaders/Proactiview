#!/usr/bin/env python3
"""Static source contracts for the Proactiview Meta / Vena AI UI."""

from pathlib import Path
import re
import unittest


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
        self.assertIn("R.string.help", home)
        self.assertTrue("addMetaPrimaryNavigation" in source,
                        "Android Meta must render the primary two-tab navigation.")
        self.assertTrue("Screen.SETTINGS" in source.split("addMetaPrimaryNavigation", 1)[1],
                        "The Settings tab must lead to the existing settings screen.")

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
        self.assertIn("static let maximumFramesPerSecond = 1", policy)

    def test_android_dat_session_and_stream_errors_are_observed_before_start(self):
        android = (ROOT / "meta-wearables/src/main/java/pl/screenreaders/metawearables/MetaWearablesController.kt").read_text(encoding="utf-8")
        session_start = android.index("activeSession.start()")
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
            "not_run", "sdk_initialization", "app_registration", "device_monitoring",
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
        report = android.split("private String buildDiagnosticsReport()", 1)[1].split("private void addMetaPrimaryNavigation()", 1)[0]
        stage_line = report.index('report.append("\\nMeta DAT diagnostic stage code: ")')
        availability_branch_end = report.index("return report.toString()")
        self.assertLess(stage_line, availability_branch_end)
        self.assertEqual(report.count("integration.lastConnectionDiagnosticStageCode()"), 1)
        error_callback_start = meta_controller.index("override fun onError(message: String)")
        error_callback = meta_controller[error_callback_start:error_callback_start + 800]
        self.assertIn("STREAM_FAILURE", error_callback)
        self.assertIn("frame.isCompressed || frame.isCodecConfig", meta_controller)
        camera_start = meta_controller.split("private fun startCamera(listener: Listener, quality: CameraQuality, isDiagnosticProbe: Boolean)", 1)[1]
        self.assertLess(
            camera_start.index("setState(State.STREAMING)"),
            camera_start.index("lastConnectionDiagnosticStage = CameraDiagnosticStage.FIRST_FRAME"),
        )
        self.assertIn("lastConnectionDiagnosticStage = .", ios_controller)
        self.assertIn("lastConnectionDiagnosticStage = .sdkInitialization", ios_controller)
        self.assertIn("metaWearables.lastConnectionDiagnosticStageCode", app_model)
        self.assertIn('let metaFrames = "; Meta DAT stage code=not_applicable"', app_model)
        self.assertNotIn("error.localizedDescription", app_model.split("func diagnosticLogText()", 1)[1].split("private func diagnostic(", 1)[0])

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
                "settings.api_key_show", "settings.api_key_hide", "settings.api_key_show_hint", "settings.api_key_hide_hint")}
            self.assertEqual(len(keys), 41, str(path))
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
        self.assertIn("if (screen == Screen.DIAGNOSTICS) refreshMetaCameraPermissionStatus()", android)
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

    def test_ios_authors_and_diagnostics_are_independent_screens(self) -> None:
        ios = (ROOT / "Apple/Sources/App/RootView.swift").read_text(encoding="utf-8")
        for token in ("AuthorsView()", "DiagnosticsView()", 'accessibilityIdentifier("home.authors")',
                      'accessibilityIdentifier("home.diagnostics")'):
            self.assertTrue(token in ios, "iOS screen contract missing " + token)

    def test_ios_meta_variant_has_two_tabs_help_and_existing_history_gating(self) -> None:
        source = (ROOT / "Apple/Sources/App/RootView.swift").read_text(encoding="utf-8")
        required = (
            "isMetaVariant",
            "TabView",
            'accessibilityIdentifier("home.help")',
            "HelpView()",
            'accessibilityIdentifier("tab.settings")',
            "model.settings.conversationTranscriptionEnabled",
            "HistoryView(favoritesOnly: false)",
            "HistoryView(favoritesOnly: true)",
            "SettingsView()",
        )
        missing = [token for token in required if token not in source]
        self.assertEqual(missing, [], "iOS Meta navigation contract is incomplete: " + ", ".join(missing))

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
        self.assertTrue("keyStore.save(normalizedKey)" in root_view, "The iOS settings screen must keep saving the key.")
        app_model = (ROOT / "Apple/Sources/App/AppModel.swift").read_text(encoding="utf-8")
        self.assertTrue(
            "TranscriptCapturePolicy.shouldCapture" in app_model,
            "The existing transcription capture policy must remain active.",
        )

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


if __name__ == "__main__":
    unittest.main()
