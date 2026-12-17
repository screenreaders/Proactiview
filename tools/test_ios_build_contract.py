#!/usr/bin/env python3
"""Static source contracts for iOS CI and accessibility wiring.

These checks do not replace Xcode/XCTest runtime verification.
"""

from pathlib import Path
import re
import unittest


ROOT = Path(__file__).resolve().parents[1]
WORKFLOW_PATH = ROOT / ".github/workflows/ios-meta-build.yml"


def workflow_step(name: str) -> str:
    workflow = WORKFLOW_PATH.read_text(encoding="utf-8")
    marker = f"      - name: {name}\n"
    _, remainder = workflow.split(marker, 1)
    return remainder.split("\n      - name: ", 1)[0]


def release_properties() -> dict[str, str]:
    path = ROOT / "version.properties"
    values: dict[str, str] = {}
    for line in path.read_text(encoding="utf-8").splitlines():
        if line.strip() and not line.lstrip().startswith("#"):
            key, value = line.split("=", 1)
            values[key.strip()] = value.strip()
    return values


class MetaSimulatorSigningTests(unittest.TestCase):
    def test_both_xctest_schemes_pass_before_archive_and_ipa_packaging(self) -> None:
        workflow = WORKFLOW_PATH.read_text(encoding="utf-8")
        test_step = workflow_step("Run both iOS test targets on an iOS simulator")
        archive_step = workflow_step("Archive unsigned iPhone app")
        package_step = workflow_step("Validate archive and package unsigned IPA")
        upload_step = workflow_step("Upload IPA and verification records")

        self.assertLess(workflow.index("Run both iOS test targets on an iOS simulator"), workflow.index("Archive unsigned iPhone app"))
        self.assertLess(workflow.index("Archive unsigned iPhone app"), workflow.index("Validate archive and package unsigned IPA"))
        self.assertIn("SCHEMES=(Proactiview-iOS Proactiview-iOS-Meta)", test_step)
        self.assertIn("exit \"$OVERALL_STATUS\"", test_step)
        failure_upload_step = workflow_step("Upload XCTest logs after failure")
        failure_export_step = workflow_step("Export XCTest result details after failure")
        self.assertIn("xcresulttool get test-results tests", failure_export_step)
        self.assertIn("if: failure()", failure_export_step)
        self.assertIn("if: success()", upload_step, "IPA upload must require success of every prior step.")
        self.assertIn(".ipa", upload_step)
        self.assertIn("if: failure()", failure_upload_step)
        self.assertNotIn(".ipa", failure_upload_step, "Failure-path upload must never include IPA.")
        self.assertIn("Proactiview-iOS-tests.log", failure_upload_step)
        self.assertIn("Proactiview-iOS-Meta-tests.log", failure_upload_step)
        self.assertIn("test -s \"$IPA\"", package_step)
        self.assertIn("test \"$DISPLAY_NAME\" = 'Proactiview- meta glasses'", package_step)
        self.assertIn("Proactiview-iOS-tests.xcresult", failure_upload_step)
        self.assertIn("Proactiview-iOS-Meta-tests.xcresult", failure_upload_step)

    def test_simulator_tests_use_ad_hoc_signing_without_disabling_signing(self) -> None:
        test_step = workflow_step("Run both iOS test targets on an iOS simulator")

        self.assertIn('CODE_SIGN_IDENTITY="-"', test_step)
        self.assertNotIn("CODE_SIGNING_ALLOWED=NO", test_step)
        self.assertNotIn("CODE_SIGNING_REQUIRED=NO", test_step)

    def test_unsigned_archive_remains_unsigned(self) -> None:
        archive_step = workflow_step("Archive unsigned iPhone app")

        self.assertIn("CODE_SIGNING_ALLOWED=NO", archive_step)
        self.assertIn("CODE_SIGNING_REQUIRED=NO", archive_step)
        self.assertIn("CODE_SIGN_IDENTITY=", archive_step)


class MobileVersionContractTests(unittest.TestCase):
    def test_meta_glasses_display_name_matches_on_apple_and_android(self) -> None:
        apple_project = (ROOT / "Apple/project.yml").read_text(encoding="utf-8")
        android_strings = (ROOT / "app/src/meta/res/values/strings.xml").read_text(encoding="utf-8")
        apple_meta_target = apple_project.split("  Proactiview-iOS-Meta:\n", 1)[1].split("\n  Proactiview-macOS:", 1)[0]

        self.assertIn("CFBundleDisplayName: Proactiview- meta glasses", apple_meta_target)
        self.assertIn(
            '<string name="app_name" translatable="false">Proactiview- meta glasses</string>',
            android_strings,
        )

    def test_gradle_accepts_only_semantic_zero_major_versions(self) -> None:
        gradle = (ROOT / "app/build.gradle").read_text(encoding="utf-8")
        match = re.search(r"def appVersionPattern = ~/([^/]+)/", gradle)
        self.assertIsNotNone(match, "Gradle must define a strict 0.x.y version pattern.")
        if match is None:
            return
        pattern = re.compile(match.group(1))
        for valid in ("0.0.0", "0.1.0", "0.999999.2"):
            with self.subTest(valid=valid):
                self.assertIsNotNone(pattern.fullmatch(valid))
        for invalid in ("1.0.0", "0.01.0", "0.1", "0.1.0-beta", "0.x.0"):
            with self.subTest(invalid=invalid):
                self.assertIsNone(pattern.fullmatch(invalid))
        self.assertIn("appVersion ==~ appVersionPattern", gradle)

    def test_gradle_requires_positive_decimal_build_and_android_version_code(self) -> None:
        gradle = (ROOT / "app/build.gradle").read_text(encoding="utf-8")
        match = re.search(r"def positiveIntegerPattern = ~/([^/]+)/", gradle)
        self.assertIsNotNone(match, "Gradle must define a strict positive-integer pattern.")
        if match is None:
            return
        pattern = re.compile(match.group(1))
        for valid in ("1", "4", "25", "2147483647"):
            with self.subTest(valid=valid):
                self.assertIsNotNone(pattern.fullmatch(valid))
        for invalid in ("", "0", "-1", "+4", "04", "4.0", "abc"):
            with self.subTest(invalid=invalid):
                self.assertIsNone(pattern.fullmatch(invalid))
        self.assertIn("buildNumber ==~ positiveIntegerPattern", gradle)
        self.assertIn("androidVersionCodeText ==~ positiveIntegerPattern", gradle)

    def test_mobile_platforms_use_version_zero_and_an_explicit_build_number(self) -> None:
        properties_path = ROOT / "version.properties"
        self.assertTrue(properties_path.is_file(), "The shared mobile version.properties file is missing.")
        properties = release_properties()
        app_version = properties.get("appVersion", "")
        build_number = properties.get("buildNumber", "")
        android_version_code = properties.get("androidVersionCode", "")

        self.assertTrue(app_version.startswith("0."), "Mobile app versioning must start in major version 0.")
        self.assertTrue(build_number.isdigit() and int(build_number) > 0, "A positive build number is required.")
        self.assertTrue(
            android_version_code.isdigit() and int(android_version_code) > 0,
            "Android versionCode must remain a positive monotonic integer.",
        )

        project = (ROOT / "Apple/project.yml").read_text(encoding="utf-8")
        gradle = (ROOT / "app/build.gradle").read_text(encoding="utf-8")
        workflow = WORKFLOW_PATH.read_text(encoding="utf-8")
        self.assertTrue(f"MARKETING_VERSION: {app_version}" in project, "Xcode marketing version is out of sync.")
        self.assertTrue(f"CURRENT_PROJECT_VERSION: {build_number}" in project, "Apple build number is out of sync.")
        macos_target = project.split("  Proactiview-macOS:\n", 1)[1].split("\n  Proactiview-iOSTests:\n", 1)[0]
        self.assertIn("MARKETING_VERSION: 4.1.0", macos_target, "Mobile versioning must not change macOS.")
        self.assertIn("CURRENT_PROJECT_VERSION: 3", macos_target, "Mobile versioning must not change macOS build number.")
        self.assertTrue("rootProject.file('version.properties')" in gradle, "Gradle must load the shared version file.")
        self.assertTrue("versionCode androidVersionCode" in gradle, "Android must use the monotonic versionCode.")
        self.assertTrue('versionName "${appVersion}+build.${buildNumber}"' in gradle, "Android versionName must expose its build number.")
        self.assertTrue('VERSION_FILE="$GITHUB_WORKSPACE/version.properties"' in workflow, "Apple CI must load the shared version file.")
        self.assertTrue("MARKETING_VERSION=\"$APP_VERSION\"" in workflow, "Apple CI must build with the shared marketing version.")
        self.assertTrue("CURRENT_PROJECT_VERSION=\"$BUILD_NUMBER\"" in workflow, "Apple CI must build with the shared build number.")
        self.assertTrue("Print :CFBundleShortVersionString" in workflow, "The archived marketing version must be read back.")
        self.assertTrue("Print :CFBundleVersion" in workflow, "The archived build number must be read back.")
        self.assertTrue("test \"$APP_VERSION_ACTUAL\" = \"$APP_VERSION\"" in workflow, "The archived marketing version must be validated.")
        self.assertTrue("test \"$BUILD_NUMBER_ACTUAL\" = \"$BUILD_NUMBER\"" in workflow, "The archived build number must be validated.")
        self.assertTrue(
            'PROACTIVIEW-META-${APP_VERSION}-build-${BUILD_NUMBER}-unsigned.ipa' in workflow,
            "The IPA filename must include both version and build number.",
        )


class AccessibilitySelectorContractTests(unittest.TestCase):
    def test_ui_tests_use_stable_identifiers_and_keep_the_audit(self) -> None:
        root_view = (ROOT / "Apple/Sources/App/RootView.swift").read_text(encoding="utf-8")
        ui_tests = (ROOT / "Apple/UITests/AccessibilityAuditTests.swift").read_text(encoding="utf-8")
        source_patterns = {
            "home.start": '.accessibilityIdentifier("home.start")',
            "home.history": '.accessibilityIdentifier("home.history")',
            "home.favorites": '.accessibilityIdentifier("home.favorites")',
            "home.settings": '.accessibilityIdentifier("home.settings")',
            "history.empty": '.accessibilityIdentifier(favoritesOnly ? "favorites.empty" : "history.empty")',
            "settings.api-key": '.accessibilityIdentifier("settings.api-key")',
        }

        for identifier, source_pattern in source_patterns.items():
            with self.subTest(identifier=identifier):
                self.assertTrue(
                    source_pattern in root_view,
                    f"RootView is missing the accessibility identifier {identifier}.",
                )
                self.assertTrue(
                    f'"{identifier}"' in ui_tests,
                    f"UI tests do not query the identifier {identifier}.",
                )

        self.assertTrue(
            "app.descendants(matching: .any)" in ui_tests,
            "UI tests must query controls without assuming a specific XCUI element type.",
        )
        self.assertIn(
            "try app.performAccessibilityAudit()",
            ui_tests,
            "The complete Apple accessibility audit must remain enabled.",
        )
        self.assertNotIn(
            ".all.subtracting(.dynamicType)",
            ui_tests,
            "The accessibility audit must not exclude Dynamic Type checks.",
        )
        self.assertIn('"-ProactiviewAppLanguage", "pl"', ui_tests)
        self.assertIn('"-AppleLanguages", "(pl)"', ui_tests)
        self.assertIn('"-AppleLocale", "pl_PL"', ui_tests)
        self.assertIn('XCTAssertEqual(start.label, "Rozpocznij rozmowę")', ui_tests)
        self.assertTrue(
            'app.buttons["Rozpocznij rozmowę"]' not in ui_tests,
            "The start NavigationLink must not be queried as a Button by localized label.",
        )


class MetaRegistrationResetContractTests(unittest.TestCase):
    def test_registration_updates_clear_stale_camera_permission(self) -> None:
        controller = (ROOT / "Apple/Sources/Services/MetaWearablesController.swift").read_text(encoding="utf-8")
        self.assertIn("self?.updateRegistrationState(state)", controller)
        self.assertIn("updateRegistrationState(wearables.registrationState)", controller)
        self.assertIn("private func updateRegistrationState(_ state: RegistrationState)", controller)
        self.assertIn("hasCameraPermission = false", controller)
        self.assertIn("hasCheckedCameraPermission = false", controller)

    def test_unregister_stops_camera_before_handoff(self) -> None:
        controller = (ROOT / "Apple/Sources/Services/MetaWearablesController.swift").read_text(encoding="utf-8")
        unregistration = controller.split("func startUnregistration() async throws", 1)[1].split("func handleURL", 1)[0]

        self.assertIn("guard await stopCamera() else", unregistration)

    def test_registered_app_can_start_official_unregistration_flow(self) -> None:
        controller = (ROOT / "Apple/Sources/Services/MetaWearablesController.swift").read_text(encoding="utf-8")
        app_model = (ROOT / "Apple/Sources/App/AppModel.swift").read_text(encoding="utf-8")
        root_view = (ROOT / "Apple/Sources/App/RootView.swift").read_text(encoding="utf-8")
        polish = (ROOT / "Apple/Resources/pl.lproj/Localizable.strings").read_text(encoding="utf-8")
        english = (ROOT / "Apple/Resources/en.lproj/Localizable.strings").read_text(encoding="utf-8")

        self.assertIn("try await wearables.startUnregistration()", controller)
        self.assertIn("func startMetaUnregistration() async", app_model)
        self.assertIn("try await metaWearables.startUnregistration()", app_model)
        self.assertIn('Button(L("settings.meta_registration_unregister"))', root_view)
        self.assertIn("model.startMetaUnregistration()", root_view)
        self.assertIn(".confirmationDialog(", root_view)
        self.assertIn('"settings.meta_registration_unregister"', polish)
        self.assertIn('"settings.meta_registration_unregister"', english)


class MetaVoiceInvocationSourceContractTests(unittest.TestCase):
    def test_listener_is_registered_before_stream_start_and_each_launch_is_acknowledged(self) -> None:
        controller = (ROOT / "Apple/Sources/Services/MetaWearablesController.swift").read_text(encoding="utf-8")
        start = controller.index("try stream.start(deviceIdentifier: identifier)")
        listener = controller.index("stream.invocationsPublisher.listen")
        self.assertLess(listener, start)
        self.assertIn("launch.responseHandle.sendSuccess(actionOutput: nil)", controller)
        self.assertIn("launch.responseHandle.sendFailure(actionOutput: nil)", controller)
        self.assertIn("stream?.stop()", controller)

    def test_launch_routes_to_call_that_starts_automatically(self) -> None:
        app_model = (ROOT / "Apple/Sources/App/AppModel.swift").read_text(encoding="utf-8")
        root_view = (ROOT / "Apple/Sources/App/RootView.swift").read_text(encoding="utf-8")
        self.assertIn("metaWearables.onVoiceInvocation =", app_model)
        self.assertIn("voiceInvocationRequestID += 1", app_model)
        self.assertIn(".onChange(of: model.voiceInvocationRequestID)", root_view)
        self.assertIn("CallView(startsAutomatically: true)", root_view)

    def test_ios_local_tts_lists_native_voices_and_discloses_engine_limit(self) -> None:
        root_view = (ROOT / "Apple/Sources/App/RootView.swift").read_text(encoding="utf-8")
        polish = (ROOT / "Apple/Resources/pl.lproj/Localizable.strings").read_text(encoding="utf-8")
        english = (ROOT / "Apple/Resources/en.lproj/Localizable.strings").read_text(encoding="utf-8")
        self.assertIn("AVSpeechSynthesisVoice.speechVoices()", root_view)
        self.assertIn("ForEach(localSystemTtsVoices, id: \\.identifier)", root_view)
        self.assertIn('"settings.local_tts_catalog_info"', polish)
        self.assertIn('"settings.local_tts_catalog_info"', english)
        self.assertIn("nie wystawia listy ani wyboru mechanizmów TTS", polish)
        self.assertIn("does not provide a list or selector for system TTS engines", english)
        app_model = (ROOT / "Apple/Sources/App/AppModel.swift").read_text(encoding="utf-8")
        transcript_speaker = (ROOT / "Apple/Sources/Services/LocalTranscriptSpeaker.swift").read_text(encoding="utf-8")
        self.assertIn("preferredVoiceIdentifier: settings.localTtsVoiceIdentifier", app_model)
        self.assertIn("utterance.voice = selectedVoice", transcript_speaker)


class MetaAuthorCreditContractTests(unittest.TestCase):
    def test_exact_accessible_meta_contact_preserves_original_author(self) -> None:
        root_view = (ROOT / "Apple/Sources/App/RootView.swift").read_text(encoding="utf-8")
        self.assertIn(
            'Link("screenreaders@gmail.com", destination: URL(string: "mailto:screenreaders@gmail.com")!)',
            root_view,
        )
        self.assertIn('Text("Tadeusz Rogowski")', root_view)
        self.assertIn('Text("Ray-Ban Meta")', root_view)
        self.assertIn('Text("Paulina Gajoch")', root_view)


class MetaRegistrationButtonContractTests(unittest.TestCase):
    def test_registration_is_a_named_button_that_starts_meta_ai_registration(self) -> None:
        root_view = (ROOT / "Apple/Sources/App/RootView.swift").read_text(encoding="utf-8")
        marker = 'Button(L("settings.meta_registration_start"))'
        start = root_view.index(marker)
        registration_button = root_view[start : start + 500]

        self.assertIn("model.startMetaRegistration()", registration_button)
        self.assertIn(".accessibilityLabel(L(\"settings.meta_registration_start\"))", registration_button)
        self.assertIn(".accessibilityHint(L(\"settings.meta_registration_hint\"))", registration_button)
        self.assertIn(".frame(minHeight: 44)", registration_button)


class MetaDeviceAvailabilityContractTests(unittest.TestCase):
    def test_dat_presence_and_live_link_state_are_separate_and_visible(self) -> None:
        controller = (ROOT / "Apple/Sources/Services/MetaWearablesController.swift").read_text(encoding="utf-8")
        root_view = (ROOT / "Apple/Sources/App/RootView.swift").read_text(encoding="utf-8")

        self.assertIn("for await identifiers in wearables.devicesStream()", controller)
        self.assertIn("self?.updateAvailability(identifiers)", controller)
        availability_start = controller.index("private func updateAvailability(")
        connection_start = controller.index("private func updateConnectionState(", availability_start)
        voice_start = controller.index("private func updateVoiceInvocationStream(", connection_start)
        availability = controller[availability_start:connection_start]
        connection = controller[connection_start:voice_start]

        self.assertIn("availabilityStatus = MetaConnectionDiagnosticPolicy.availabilityStatus(deviceCount: identifiers.count)", availability)
        self.assertNotIn("isDeviceConnected", availability)
        self.assertIn("deviceForIdentifier($0)?.linkState == .connected", connection)
        self.assertNotIn("availabilityStatus", connection)
        self.assertIn('L("settings.meta_connection")', root_view)
        self.assertIn('L("settings.meta_detected")', root_view)
        self.assertIn('L("meta.detection_unknown")', root_view)


class GeminiTranscriptPreferenceContractTests(unittest.TestCase):
    def test_history_and_favorites_navigation_follow_saved_preference(self) -> None:
        root_view = (ROOT / "Apple/Sources/App/RootView.swift").read_text(encoding="utf-8")
        gate_start = root_view.index("if model.settings.conversationTranscriptionEnabled {")
        history = root_view.index("HistoryView(favoritesOnly: false)", gate_start)
        favorites = root_view.index("HistoryView(favoritesOnly: true)", history)
        gate_end = root_view.index("\n                    }\n\n                    NavigationLink {", favorites)
        gated_navigation = root_view[gate_start:gate_end]

        self.assertIn('"home.history"', gated_navigation)
        self.assertIn('"home.favorites"', gated_navigation)
        self.assertIn(
            'Toggle(L("settings.conversation_transcription"), isOn: $draft.conversationTranscriptionEnabled)',
            root_view,
        )
        self.assertIn('await model.saveSettings(newValue)', root_view)

    def test_disabling_discards_only_live_text_and_blocks_new_archive_writes(self) -> None:
        app_model = (ROOT / "Apple/Sources/App/AppModel.swift").read_text(encoding="utf-8")
        settings_start = app_model.index("func saveSettings(_ newSettings: AppSettings) async {")
        settings_end = app_model.index("\n    func startMetaRegistration()", settings_start)
        settings_body = app_model[settings_start:settings_end]
        capture_start = app_model.index("private func appendTranscript(")
        capture_end = app_model.index("\n    private func finishWithError(", capture_start)
        capture_body = app_model[capture_start:capture_end]

        self.assertIn("liveTranscript.removeAll()", settings_body)
        self.assertIn("continuedConversationID = nil", settings_body)
        self.assertNotIn("conversations.removeAll()", settings_body)
        self.assertIn("TranscriptCapturePolicy.shouldCapture", capture_body)
        self.assertIn(
            "guard settings.conversationTranscriptionEnabled, !liveTranscript.isEmpty else { return }",
            app_model,
        )


class CameraQualitySeparationContractTests(unittest.TestCase):
    def test_phone_and_meta_settings_feed_their_own_camera_callers(self) -> None:
        root_view = (ROOT / "Apple/Sources/App/RootView.swift").read_text(encoding="utf-8")
        app_model = (ROOT / "Apple/Sources/App/AppModel.swift").read_text(encoding="utf-8")

        self.assertIn("selection: $draft.phoneCameraFrameQuality", root_view)
        self.assertIn("selection: $draft.metaCameraFrameQuality", root_view)
        self.assertIn("quality: settings.phoneCameraFrameQuality", app_model)
        self.assertIn("quality: settings.metaCameraFrameQuality", app_model)


class VoiceCallTerminationContractTests(unittest.TestCase):
    def test_explicit_voice_end_call_tool_ends_only_an_active_audible_call(self) -> None:
        protocol = (ROOT / "Apple/Sources/Services/GeminiLiveProtocol.swift").read_text(encoding="utf-8")
        app_model = (ROOT / "Apple/Sources/App/AppModel.swift").read_text(encoding="utf-8")
        tool_start = app_model.index('if call.name == "end_call" {')
        tool_end = app_model.index('\n            if call.name == "take_photo"', tool_start)
        end_call_handler = app_model[tool_start:tool_end]

        self.assertIn("Call end_call immediately only when the current user clearly asks aloud", protocol)
        self.assertIn('"name": "end_call"', protocol)
        self.assertIn("isMicrophoneEnabled", end_call_handler)
        self.assertIn("connectionCuePlayed", end_call_handler)
        self.assertIn("callState == .connected || callState == .reconnecting", end_call_handler)
        self.assertIn('response: ["ended": true]', end_call_handler)
        self.assertIn("await endConversation()", end_call_handler)
        self.assertIn('response: ["error": "Live voice input is paused or unavailable"]', end_call_handler)


if __name__ == "__main__":
    unittest.main()
