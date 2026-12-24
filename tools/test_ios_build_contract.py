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


class ProductNameLocalizationContractTests(unittest.TestCase):
    def test_ios_user_visible_localizations_use_vena_ai(self):
        localizations = sorted((ROOT / "Apple/Resources").glob("*.lproj/Localizable.strings"))
        self.assertEqual(len(localizations), 14)
        for path in localizations:
            with self.subTest(localization=path.parent.name):
                text = path.read_text(encoding="utf-8")
                app_name = re.search(r'(?m)^\s*"app.name"\s*=\s*"([^"\n]*)";$', text)
                if app_name is None:
                    self.fail(f"Missing app name in {path}")
                self.assertEqual(app_name.group(1), "Vena AI")
                self.assertNotIn("Proactiview", text)

    def test_new_greeting_model_and_settings_sections_are_localized(self) -> None:
        required_keys = (
            "settings.greeting",
            "settings.live_model",
            "settings.refresh_live_models",
            "settings.shortcuts_section",
            "settings.integrations_section",
        )
        localizations = sorted((ROOT / "Apple/Resources").glob("*.lproj/Localizable.strings"))
        self.assertEqual(len(localizations), 14)
        for path in localizations:
            text = path.read_text(encoding="utf-8")
            translations = {
                match.group(1): match.group(2).strip()
                for match in re.finditer(r'(?m)^\s*"([^"\n]+)"\s*=\s*"([^"\n]*)";$', text)
            }
            for key in required_keys:
                with self.subTest(localization=path.parent.name, key=key):
                    self.assertTrue(translations.get(key), f"Missing or empty translation for {key} in {path}")


class DiagnosticLogClearControlContractTests(unittest.TestCase):
    def test_diagnostics_view_has_an_accessible_log_clear_button(self) -> None:
        root_view = (ROOT / "Apple/Sources/App/RootView.swift").read_text(encoding="utf-8")
        app_model = (ROOT / "Apple/Sources/App/AppModel.swift").read_text(encoding="utf-8")
        voice_diagnostics = (ROOT / "Apple/Sources/Services/GeminiVoiceService.swift").read_text(encoding="utf-8")

        self.assertTrue('Button(L("diagnostics.clear_logs"))' in root_view, "missing clear button")
        self.assertTrue('model.clearDiagnosticLogs()' in root_view, "button is not wired to the model")
        self.assertTrue('"diagnostics.clear-logs"' in root_view, "missing stable accessibility identifier")
        self.assertTrue("func clearDiagnosticLogs()" in app_model, "missing model clear method")
        self.assertTrue("DiagnosticLogStore.shared.clearAll()" in app_model, "model does not clear both log files")
        self.assertTrue("DiagnosticLogStore.shared.appendVoicePreview(message)" in voice_diagnostics, "voice log writer bypasses the shared store")
        self.assertTrue("DiagnosticLogStore.shared.voicePreviewReportText()" in voice_diagnostics, "report bypasses the shared voice log")
        self.assertTrue(".disabled(!model.canClearDiagnosticLogs)" in root_view, "clear button is not guarded during active diagnostics")

    def test_log_clear_is_guarded_in_both_ui_and_model(self) -> None:
        root_view = (ROOT / "Apple/Sources/App/RootView.swift").read_text(encoding="utf-8")
        app_model = (ROOT / "Apple/Sources/App/AppModel.swift").read_text(encoding="utf-8")
        clear_method = app_model.split("func clearDiagnosticLogs()", 1)[1].split("func diagnosticLogText()", 1)[0]
        policy = app_model.split("var canClearDiagnosticLogs: Bool", 1)[1].split("func diagnosticLogText()", 1)[0]

        self.assertIn(".disabled(!model.canClearDiagnosticLogs)", root_view)
        self.assertIn("guard canClearDiagnosticLogs else { return false }", clear_method)
        for active_state in (".connecting", ".connected", ".reconnecting"):
            self.assertIn(active_state, policy)
        self.assertIn("previewingVoiceID == nil", policy)
        self.assertIn("isDeviceDiagnosticRunning", policy)
        self.assertIn("!metaWearables.isConnectionDiagnosticRunning", policy)

    def test_log_clear_messages_are_localized_in_every_ios_language(self) -> None:
        localizations = sorted((ROOT / "Apple/Resources").glob("*.lproj/Localizable.strings"))
        self.assertEqual(len(localizations), 14)
        for path in localizations:
            with self.subTest(localization=path.parent.name):
                text = path.read_text(encoding="utf-8")
                lines = text.splitlines()
                for key in ("diagnostics.clear_logs", "diagnostics.logs_cleared"):
                    found = any(
                        line.startswith(f'"{key}" = "') and line.endswith('";')
                        for line in lines
                    )
                    self.assertTrue(found, f"missing non-empty localization for {key} in {path.parent.name}")


class GeminiLiveTestModuleImportContractTests(unittest.TestCase):
    def test_model_catalog_test_imports_the_generated_meta_module(self) -> None:
        test_source = (ROOT / "Apple/Tests/GeminiLiveModelCatalogTests.swift").read_text(encoding="utf-8")
        expected_imports = "\n".join((
            "#if canImport(ProactiviewMeta)",
            "@testable import ProactiviewMeta",
            "#elseif canImport(Proactiview)",
            "@testable import Proactiview",
            "#endif",
        ))

        self.assertIn(expected_imports, test_source)


class GeminiLiveVideoDeliveryContractTests(unittest.TestCase):
    def test_live_configuration_arguments_follow_the_declared_property_order(self) -> None:
        app_model = (ROOT / "Apple/Sources/App/AppModel.swift").read_text(encoding="utf-8")
        start = app_model.index("let configuration = GeminiLiveConfiguration(", app_model.index("func startConversation"))
        end = app_model.index("try await transport.connect", start)
        configuration = app_model[start:end]

        self.assertLess(
            configuration.index("history:"),
            configuration.index("greeting:"),
            "Swift requires initializer arguments in the same order as the declared properties",
        )

    def test_interactive_call_enables_video_independently_of_initial_camera_permission(self) -> None:
        app_model = (ROOT / "Apple/Sources/App/AppModel.swift").read_text(encoding="utf-8")
        start = app_model.index("let configuration = GeminiLiveConfiguration(", app_model.index("func startConversation"))
        end = app_model.index("try await transport.connect", start)
        configuration = app_model[start:end]

        self.assertIn(
            "videoEnabled: GeminiLiveConfiguration.interactiveCallSupportsVideo",
            configuration,
            "interactive camera can start after setup, so initial permission must not disable Gemini video input",
        )
        self.assertNotIn("videoEnabled: shouldStartCameraForSession", configuration)

    def test_server_usage_metadata_is_logged_as_input_modality_evidence(self) -> None:
        protocol = (ROOT / "Apple/Sources/Services/GeminiLiveProtocol.swift").read_text(encoding="utf-8")
        transport = (ROOT / "Apple/Sources/Services/GeminiLiveTransport.swift").read_text(encoding="utf-8")
        app_model = (ROOT / "Apple/Sources/App/AppModel.swift").read_text(encoding="utf-8")

        self.assertIn("promptTokensDetails", protocol)
        self.assertIn("inputModalities", protocol)
        self.assertIn(".serverInputModalities", transport)
        self.assertIn("Gemini usageMetadata: modalności wejściowe=", app_model)

    def test_websocket_send_is_not_described_as_server_acknowledgement(self) -> None:
        app_model = (ROOT / "Apple/Sources/App/AppModel.swift").read_text(encoding="utf-8")

        self.assertNotIn('diagnostic("wysłano media typ=', app_model)
        self.assertIn('diagnostic("WebSocket send lokalnie zakończony typ=', app_model)


class MetaSimulatorSigningTests(unittest.TestCase):
    def test_meta_xctest_passes_before_archive_and_ipa_packaging(self) -> None:
        workflow = WORKFLOW_PATH.read_text(encoding="utf-8")
        test_step = workflow_step("Run iOS Meta unit and UI tests on a simulator")
        archive_step = workflow_step("Archive unsigned iPhone app")
        package_step = workflow_step("Validate archive and package unsigned IPA")
        upload_step = workflow_step("Upload IPA and verification records")

        self.assertLess(workflow.index("Run iOS Meta unit and UI tests on a simulator"), workflow.index("Archive unsigned iPhone app"))
        self.assertLess(workflow.index("Archive unsigned iPhone app"), workflow.index("Validate archive and package unsigned IPA"))
        self.assertIn("SCHEMES=(Proactiview-iOS-Meta)", test_step)
        self.assertIn("exit \"$OVERALL_STATUS\"", test_step)
        failure_upload_step = workflow_step("Upload XCTest logs after failure")
        failure_export_step = workflow_step("Export XCTest result details after failure")
        self.assertIn("xcresulttool get test-results tests", failure_export_step)
        self.assertIn("if: failure()", failure_export_step)
        self.assertIn("if: success()", upload_step, "IPA upload must require success of every prior step.")
        self.assertIn(".ipa", upload_step)
        self.assertIn("if: failure()", failure_upload_step)
        self.assertNotIn(".ipa", failure_upload_step, "Failure-path upload must never include IPA.")
        self.assertNotIn("Proactiview-iOS-tests.log", failure_upload_step)
        self.assertIn("Proactiview-iOS-Meta-tests.log", failure_upload_step)
        self.assertIn("test -s \"$IPA\"", package_step)
        self.assertIn("test \"$BUNDLE_ID\" = 'info.screenreaders.vena'", package_step)
        self.assertIn("test \"$META_VARIANT\" = 'true'", package_step)
        self.assertIn("test \"$DISPLAY_NAME\" = 'Vena AI'", package_step)
        self.assertNotIn("Proactiview-iOS-tests.xcresult", failure_upload_step)

    def test_ipa_artifact_upload_has_one_guarded_retry(self) -> None:
        workflow = WORKFLOW_PATH.read_text(encoding="utf-8")
        primary = workflow_step("Upload IPA and verification records")
        retry_name = "Retry IPA and verification records upload once"
        self.assertIn(f"      - name: {retry_name}\n", workflow, "A single guarded retry is required after transient upload failure.")
        retry = workflow_step(retry_name)

        self.assertIn("id: upload-primary", primary)
        self.assertIn("continue-on-error: true", primary)
        self.assertIn("if: steps.upload-primary.outcome == 'failure'", retry)
        self.assertIn("overwrite: true", retry)
        self.assertIn("if-no-files-found: error", primary)
        self.assertIn("if-no-files-found: error", retry)
        self.assertEqual(primary.count("actions/upload-artifact@"), 1)
        self.assertEqual(retry.count("actions/upload-artifact@"), 1)
        self.assertEqual(
            primary.split("uses: ", 1)[1].splitlines()[0],
            retry.split("uses: ", 1)[1].splitlines()[0],
        )
        self.assertIn("BUILD-RECEIPT.txt", primary)
        self.assertIn("BUILD-RECEIPT.txt", retry)
        self.assertLess(
            workflow.index("Upload IPA and verification records"),
            workflow.index("Retry IPA and verification records upload once"),
        )

    def test_xcodegen_bootstrap_uses_a_pinned_prebuilt_release_with_checksum(self) -> None:
        step = workflow_step("Install XcodeGen when needed")
        self.assertIn("XCODEGEN_VERSION=2.49.1", step)
        self.assertIn(
            "https://github.com/yonaskolb/XcodeGen/releases/download/${XCODEGEN_VERSION}/xcodegen.zip",
            step,
        )
        self.assertIn("85a9fc411a8d0c1679093b9cd56f6cc4d6b360758eb8a0819cc730e10730f63b", step)
        self.assertIn("shasum -a 256", step)
        self.assertIn("ditto -x -k", step)
        self.assertNotIn("brew install xcodegen", step)

    def test_simulator_tests_use_ad_hoc_signing_without_disabling_signing(self) -> None:
        test_step = workflow_step("Run iOS Meta unit and UI tests on a simulator")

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

        self.assertIn("CFBundleDisplayName: Vena AI", apple_meta_target)
        self.assertIn(
            '<string name="app_name" translatable="false">Vena AI</string>',
            android_strings,
        )

    def test_android_native_package_is_arm64_only(self) -> None:
        gradle = (ROOT / "app/build.gradle").read_text(encoding="utf-8")
        self.assertRegex(gradle, r"abiFilters\s+'arm64-v8a'")
        self.assertNotRegex(gradle, r"abiFilters[^\n]*(?:armeabi-v7a|x86(?:_64)?)")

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
        self.assertEqual(
            app_version,
            f"0.1.{build_number}",
            "Mobile patch version must track the explicit build number (0.1.19, 0.1.20, ...).",
        )
        self.assertTrue(
            android_version_code.isdigit() and int(android_version_code) > 0,
            "Android versionCode must remain a positive monotonic integer.",
        )

        project = (ROOT / "Apple/project.yml").read_text(encoding="utf-8")
        gradle = (ROOT / "app/build.gradle").read_text(encoding="utf-8")
        workflow = WORKFLOW_PATH.read_text(encoding="utf-8")
        self.assertIn(f"MARKETING_VERSION: {app_version}", project, "Xcode marketing version is out of sync.")
        self.assertIn(f"CURRENT_PROJECT_VERSION: {build_number}", project, "Apple build number is out of sync.")
        self.assertTrue("rootProject.file('version.properties')" in gradle, "Gradle must load the shared version file.")
        self.assertTrue("versionCode = androidVersionCode" in gradle, "Android must use the monotonic versionCode.")
        self.assertTrue('versionName = "${appVersion}+build.${buildNumber}"' in gradle, "Android versionName must expose its build number.")
        self.assertTrue('VERSION_FILE="$GITHUB_WORKSPACE/version.properties"' in workflow, "Apple CI must load the shared version file.")
        self.assertTrue("MARKETING_VERSION=\"$APP_VERSION\"" in workflow, "Apple CI must build with the shared marketing version.")
        self.assertTrue("CURRENT_PROJECT_VERSION=\"$BUILD_NUMBER\"" in workflow, "Apple CI must build with the shared build number.")
        self.assertTrue("Print :CFBundleShortVersionString" in workflow, "The archived marketing version must be read back.")
        self.assertTrue("Print :CFBundleVersion" in workflow, "The archived build number must be read back.")
        self.assertTrue("test \"$APP_VERSION_ACTUAL\" = \"$APP_VERSION\"" in workflow, "The archived marketing version must be validated.")
        self.assertTrue("test \"$BUILD_NUMBER_ACTUAL\" = \"$BUILD_NUMBER\"" in workflow, "The archived build number must be validated.")
        self.assertTrue(
            'VENA-AI-META-${APP_VERSION}-build-${BUILD_NUMBER}-unsigned.ipa' in workflow,
            "The IPA filename must include both version and build number.",
        )


class MetaBluetoothClassicTransportContractTests(unittest.TestCase):
    def test_meta_development_build_declares_the_reference_bluetooth_classic_transport(self) -> None:
        project = (ROOT / "Apple/project.yml").read_text(encoding="utf-8")
        target = project.split("  Proactiview-iOS-Meta:\n", 1)[1].split("\n  Proactiview-macOS:", 1)[0]

        self.assertRegex(
            target,
            r"(?m)^\s*UISupportedExternalAccessoryProtocols:\s*$",
            "The Meta iOS target must opt into the glasses' Bluetooth Classic transport.",
        )
        self.assertRegex(
            target,
            r"(?m)^\s*-\s*com\.meta\.ar\.wearable\s*$",
            "The Meta accessory protocol must match the working Gemini reference IPA.",
        )
        background_modes = target.split("        UIBackgroundModes:\n", 1)[1].split(
            "        CFBundleURLTypes:", 1
        )[0]
        self.assertIn("          - external-accessory", background_modes)

        entitlements = (ROOT / "Apple/Supporting/Proactiview-iOS-Meta.entitlements").read_text(
            encoding="utf-8"
        )
        self.assertNotIn("com.apple.developer.networking.HotspotConfiguration", entitlements)
        self.assertNotIn("com.apple.developer.networking.wifi-info", entitlements)

        archive_validation = workflow_step("Validate archive and package unsigned IPA")
        self.assertIn("Print :UISupportedExternalAccessoryProtocols:0", archive_validation)
        self.assertIn("test \"$META_ACCESSORY_PROTOCOL\" = 'com.meta.ar.wearable'", archive_validation)
        self.assertIn("grep -Fq 'external-accessory'", archive_validation)
        self.assertIn(
            "Camera transport: Bluetooth Classic via com.meta.ar.wearable (development/sideload only)",
            archive_validation,
        )


class GeminiSystemPromptParityContractTests(unittest.TestCase):
    def test_ios_loads_polish_system_prompt_from_the_android_shared_resource(self):
        project = (ROOT / "Apple/project.yml").read_text(encoding="utf-8")
        settings = (ROOT / "Apple/Sources/Core/AppSettings.swift").read_text(encoding="utf-8")
        shared_resource = "Resources/gemini_system_instruction_pl.txt"
        ios_resource = (ROOT / "Apple/Resources/gemini_system_instruction_pl.txt").read_bytes()
        android_resource = (ROOT / "app/src/main/res/raw/gemini_system_instruction_pl.txt").read_bytes()

        self.assertEqual(ios_resource, android_resource, "Apple and Android must bundle the same Polish system prompt.")
        self.assertEqual(project.count(shared_resource), 3)
        self.assertIn("Bundle(for: AppSettingsBundleToken.self)", settings)
        self.assertIn("gemini_system_instruction_pl", settings)
        self.assertIn('if languageCode == "pl"', settings)
        tests = (ROOT / "Apple/Tests/LocalTtsAndMetaPolicyTests.swift").read_text(encoding="utf-8")
        self.assertIn("testPolishGeminiPromptUsesSharedSystemInstructionAndMigratesLegacyDefault", tests)
        self.assertIn("Bundle(for: AppSettingsBundleToken.self)", tests)
        self.assertIn("XCTAssertEqual(prompt, bundledPrompt)", tests)
        self.assertIn('XCTAssertEqual(migrated.systemInstruction, prompt)', tests)
        ui_tests = (ROOT / "Apple/UITests/AccessibilityAuditTests.swift").read_text(encoding="utf-8")
        self.assertIn('app.tabBars.buttons["Ustawienia"]', ui_tests)
        self.assertIn('arguments.contains("-ui-test-reset-state")', ui_tests)
        self.assertIn('launchApp(with: ["-ui-test-reset-state"])', ui_tests)
        self.assertIn("XCTAssertTrue(findings.isEmpty", ui_tests)
        self.assertIn("XCTAssertGreaterThan(largeTitle.frame.height, standardTitleHeight)", ui_tests)


class LocalTtsLanguageParityContractTests(unittest.TestCase):
    def test_selected_language_filters_online_catalog_without_erasing_saved_local_voice(self):
        android_voices = (ROOT / "app/src/main/java/pl/proactivelive/app/GeminiVoices.java").read_text(encoding="utf-8")
        apple_voices = (ROOT / "Apple/Sources/Services/GeminiVoiceService.swift").read_text(encoding="utf-8")
        apple_speaker = (ROOT / "Apple/Sources/Services/LocalTranscriptSpeaker.swift").read_text(encoding="utf-8")
        apple_policy = (ROOT / "Apple/Sources/Core/LocalTtsPolicy.swift").read_text(encoding="utf-8")
        apple_settings = (ROOT / "Apple/Sources/App/RootView.swift").read_text(encoding="utf-8")
        android_speaker = (ROOT / "app/src/main/java/pl/proactivelive/app/LocalTranscriptSpeaker.java").read_text(encoding="utf-8")
        android_policy = (ROOT / "app/src/main/java/pl/proactivelive/app/LocalTtsVoicePolicy.java").read_text(encoding="utf-8")

        self.assertIn("locale.getLanguage().equals(Locale.forLanguageTag(tag).getLanguage())", android_voices)
        self.assertIn("GeminiVoices.filterToLanguage(", (ROOT / "app/src/main/java/pl/proactivelive/app/MainActivity.java").read_text(encoding="utf-8"))
        self.assertIn("Locale(identifier: tag).language.languageCode?.identifier == language", apple_voices)
        self.assertIn("static func matchesLanguage", apple_policy)
        self.assertIn("LocalTtsVoicePolicy.matchesLanguage(requestedVoice.language, languageCode: languageCode)", apple_speaker)
        self.assertNotIn("AVSpeechSynthesisVoice.speechVoices()", apple_settings)
        self.assertNotIn("localSystemTtsVoicesForSelectedLanguage", apple_settings)
        self.assertNotIn("draft.localTtsVoiceIdentifier = nil", apple_settings)
        self.assertIn("LocalTtsVoicePolicy.selectOfflineVoice", android_speaker)
        self.assertIn("requestedLocale.getLanguage().equalsIgnoreCase(voice.locale().getLanguage())", android_policy)


class PrivacySafeDiagnosticContractTests(unittest.TestCase):
    def test_copied_diagnostics_redact_sdk_and_system_error_descriptions(self) -> None:
        app_model = (ROOT / "Apple/Sources/App/AppModel.swift").read_text(encoding="utf-8")
        audio_engine = (ROOT / "Apple/Sources/Services/LiveAudioEngine.swift").read_text(encoding="utf-8")
        self.assertIn('diagnostic("kamera Meta DAT: błąd strumienia")', app_model)
        self.assertNotIn('diagnostic("kamera Meta DAT: \\(message)")', app_model)
        self.assertNotIn('diagnostic("kamera Meta DAT: \\(error.localizedDescription)")', app_model)
        self.assertNotIn('"audio: błąd wznowienia nr \\(attempt): \\(error.localizedDescription)"', audio_engine)
        self.assertNotIn('"audio: błąd natychmiastowego wznowienia: \\(error.localizedDescription)"', audio_engine)
        self.assertNotIn("portName", audio_engine)


class MetaWhatsNewContractTests(unittest.TestCase):
    def test_meta_home_has_localized_release_notes_and_one_time_build_notice(self):
        root_view = (ROOT / "Apple/Sources/App/RootView.swift").read_text(encoding="utf-8")
        whats_new_destination = root_view.split(
            "#if os(iOS)\n    private var whatsNewDestination: some View {", 1
        )[1].split("#else", 1)[0]
        self.assertIn("return WhatsNewView(version: version)", whats_new_destination)
        home = root_view.split("private var homeList: some View", 1)[1]
        home_list = home.split("#if os(iOS)\n    private var metaTabs:", 1)[0]
        self.assertNotIn("NavigationLink(value: HomeRoute.whatsNew)", home_list)
        self.assertNotIn('accessibilityIdentifier("home.whats-new")', home_list)
        settings_links = root_view.split('Section(L("home.help")) {', 1)[1].split(
            'Section(L("settings.about_section")) {', 1
        )[0]
        self.assertIn("SettingsWhatsNewDestination()", settings_links)
        self.assertIn('accessibilityIdentifier("settings.whats-new")', settings_links)
        self.assertIn("@AppStorage(\"VenaAIMetaLastSeenWhatsNewBuild\")", root_view)
        self.assertIn("CFBundleVersion", root_view)
        self.assertIn("guard isMetaVariant else { return }", root_view)
        self.assertIn("homeNavigationPath = [.whatsNew]", root_view)
        self.assertIn('accessibilityIdentifier("whats-new.version")', root_view)
        self.assertIn('accessibilityIdentifier("whats-new.content")', root_view)

        required = {"home.whats_new", "whats_new.version", "whats_new.content"}
        localizations = sorted((ROOT / "Apple/Resources").glob("*.lproj/Localizable.strings"))
        self.assertEqual(len(localizations), 14)
        for path in localizations:
            text = path.read_text(encoding="utf-8")
            entries = re.findall(r'^"([^"\n]+)"\s*=', text, re.M)
            self.assertEqual(len(entries), len(set(entries)), str(path))
            self.assertTrue(required.issubset(set(entries)), str(path))
            version_line = next(line for line in text.splitlines() if line.startswith('"whats_new.version"'))
            self.assertEqual(version_line.count("%@"), 1, str(path))
            content_line = next(line for line in text.splitlines() if line.startswith('"whats_new.content"'))
            self.assertGreater(len(content_line), 80, str(path))


class DiagnosticLogContractTests(unittest.TestCase):
    def test_settings_read_failure_is_in_the_copyable_diagnostic_log(self) -> None:
        app_model = (ROOT / "Apple/Sources/App/AppModel.swift").read_text(encoding="utf-8")
        load = app_model.split("func load() async {", 1)[1].split("func saveSettings", 1)[0]
        diagnostic_log = app_model.split("func diagnosticLogText() -> String {", 1)[1].split("private func diagnostic(", 1)[0]

        self.assertEqual(load.count("do {"), 2)
        self.assertEqual(load.count("catch {"), 2)
        self.assertLess(load.index("catch {"), load.index("try await settingsStore.load()"))
        settings_error = load.split("try await settingsStore.load()", 1)[1]
        self.assertIn('diagnostic("settings_read_error category_code=\\(code)")', settings_error)
        self.assertIn("let entries = (try? String(contentsOf: diagnosticURL, encoding: .utf8))", diagnostic_log)
        self.assertIn('return header + "Testy urządzeń: "', diagnostic_log)
        self.assertIn("phoneCameraDiagnostic.state.rawValue", diagnostic_log)
        self.assertIn("microphoneDiagnostic.state.rawValue", diagnostic_log)
        self.assertIn("geminiConnectionDiagnostic.state.rawValue", diagnostic_log)

    def test_voice_preview_session_can_be_stubbed_and_402_is_not_retried(self) -> None:
        service = (ROOT / "Apple/Sources/Services/GeminiVoiceService.swift").read_text(encoding="utf-8")
        tests = (ROOT / "Apple/Tests/GeminiVoiceServiceTests.swift").read_text(encoding="utf-8")
        self.assertIn('session: URLSession = .shared', service)
        self.assertIn('if status == 402', service)
        self.assertIn('testHttp402IsReportedAsPaymentRequiredAndIsNotRetried', tests)
        self.assertIn('requestCount, 1', tests)

    def test_meta_sdk_120_stream_failures_are_projected_to_safe_diagnostic_codes(self) -> None:
        project = (ROOT / "Apple/project.yml").read_text(encoding="utf-8")
        controller = (ROOT / "Apple/Sources/Services/MetaWearablesController.swift").read_text(encoding="utf-8")
        tests = (ROOT / "Apple/Tests/LocalTtsAndMetaPolicyTests.swift").read_text(encoding="utf-8")
        self.assertIn('exactVersion: 1.2.0', project)
        self.assertIn('MetaWearablesDiagnosticCode.stream(error)', controller)
        self.assertIn('stream_local_network_permission_denied', tests)
        self.assertIn('private diagnostic detail', tests)

    def test_stream_stopped_does_not_replace_a_specific_stream_error(self) -> None:
        controller = (ROOT / "Apple/Sources/Services/MetaWearablesController.swift").read_text(encoding="utf-8")
        stopped_handler = controller.split("case .stopped:", 1)[1].split("default:", 1)[0]
        self.assertIn("lastConnectionDiagnosticErrorCode == nil", stopped_handler)
        self.assertIn('lastConnectionDiagnosticErrorCode = "stream_stopped_without_error"', stopped_handler)

    def test_stale_meta_session_callbacks_cannot_mutate_the_new_camera_session(self) -> None:
        controller = (ROOT / "Apple/Sources/Services/MetaWearablesController.swift").read_text(encoding="utf-8")
        policy = (ROOT / "Apple/Sources/Core/MetaConnectionDiagnosticPolicy.swift").read_text(encoding="utf-8")
        self.assertIn("MetaCameraSessionGeneration", policy)
        self.assertIn("sessionCallbackGeneration.beginNewSession()", controller)
        self.assertIn("sessionCallbackGeneration.invalidate()", controller)
        self.assertIn("handleUnexpectedSessionStop(generation: generation)", controller)
        self.assertIn("handleUnexpectedSessionError(error, generation: generation)", controller)
        self.assertIn("handleUnexpectedSessionStop(generation: UInt64)", controller)
        self.assertIn("handleUnexpectedSessionError(_ error: DeviceSessionError, generation: UInt64)", controller)
        self.assertGreaterEqual(controller.count("sessionCallbackGeneration.isCurrent(generation)"), 4)
        self.assertIn("publishFrame(jpeg, generation: generation)", controller)
        stop = controller.split("func stopCamera() async -> Bool {", 1)[1]
        self.assertLess(stop.index("sessionCallbackGeneration.invalidate()"), stop.index("sessionTask?.cancel()"))
        stopped = controller.split("private func handleUnexpectedSessionStop(generation: UInt64) async {", 1)[1]
        self.assertIn("let cleanupGeneration = sessionCallbackGeneration.invalidate()", stopped)
        self.assertIn("sessionCallbackGeneration.isCurrent(cleanupGeneration)", stopped)

    def test_voice_http_402_has_specific_no_retry_diagnostic(self) -> None:
        service = (ROOT / "Apple/Sources/Services/GeminiVoiceService.swift").read_text(encoding="utf-8")
        self.assertIn('if status == 402', service)
        self.assertIn('api payment_required voice=', service)
        self.assertIn('throw GeminiVoiceError.paymentRequired', service)
        self.assertIn('case .paymentRequired:', service)
        self.assertIn('errorDescription ?? L("settings.voice_preview_error")', (ROOT / "Apple/Sources/App/AppModel.swift").read_text(encoding="utf-8"))

    def test_meta_connection_detail_uses_safe_sdk_error_projection(self) -> None:
        policy = (ROOT / "Apple/Sources/Core/MetaConnectionDiagnosticPolicy.swift").read_text(encoding="utf-8")
        controller = (ROOT / "Apple/Sources/Services/MetaWearablesController.swift").read_text(encoding="utf-8")
        view = (ROOT / "Apple/Sources/App/RootView.swift").read_text(encoding="utf-8")
        self.assertIn('lastConnectionDiagnosticErrorCode = MetaWearablesDiagnosticCode.error(error)', controller)
        self.assertIn('diagnostics.meta.connection-test.detail', view)
        self.assertIn('L("settings.meta_connection_test_detail")', view)
        self.assertIn('meta diagnostic stage=', controller)
        app_model = (ROOT / "Apple/Sources/App/AppModel.swift").read_text(encoding="utf-8")
        self.assertIn('ostatni test DAT: etap=', app_model)
        self.assertIn('zgoda kamery=', app_model)
        self.assertIn('błąd=', app_model)
        self.assertIn('private-token-value', (ROOT / "Apple/Tests/LocalTtsAndMetaPolicyTests.swift").read_text(encoding="utf-8"))
        self.assertIn('allowedDomains', policy)

    def test_diagnostics_copy_includes_pcm_and_camera_event_log(self) -> None:
        app_model = (ROOT / "Apple/Sources/App/AppModel.swift").read_text(encoding="utf-8")
        root_view = (ROOT / "Apple/Sources/App/RootView.swift").read_text(encoding="utf-8")
        audio_engine = (ROOT / "Apple/Sources/Services/LiveAudioEngine.swift").read_text(encoding="utf-8")
        self.assertIn("func diagnosticLogText() -> String", app_model)
        self.assertIn("VoicePreviewDiagnostics.reportText()", app_model)
        self.assertIn("PCM przekazany do Gemini", app_model)
        self.assertIn("kamera Meta DAT: klatka przekazana", app_model)
        self.assertIn("UIPasteboard.general.string = model.diagnosticLogText()", root_view)
        self.assertIn("błąd konwersji PCM", audio_engine)
        controller = (ROOT / "Apple/Sources/Services/MetaWearablesController.swift").read_text(encoding="utf-8")
        policy = (ROOT / "Apple/Sources/Core/MetaConnectionDiagnosticPolicy.swift").read_text(encoding="utf-8")
        self.assertIn("lastConnectionDiagnosticStageCode", controller)
        self.assertIn('case frameDecodeFailed', controller)
        self.assertIn('case frameDecode = "frame_decode"', policy)
        self.assertIn('case streamFailure = "stream_failure"', policy)
        error_callback_start = controller.index("camera.stream.errorPublisher.listen")
        self.assertIn(".streamFailure", controller[error_callback_start:error_callback_start + 800])
        self.assertIn("ostatni test DAT: etap=", app_model)
        self.assertIn("zgoda kamery=", app_model)


class AccessibilitySelectorContractTests(unittest.TestCase):
    def test_ui_tests_use_stable_identifiers_and_keep_the_audit(self) -> None:
        root_view = (ROOT / "Apple/Sources/App/RootView.swift").read_text(encoding="utf-8")
        ui_tests = (ROOT / "Apple/UITests/AccessibilityAuditTests.swift").read_text(encoding="utf-8")
        source_patterns = {
            "home.start": '.accessibilityIdentifier("home.start")',
            "home.history": '.accessibilityIdentifier("home.history")',
            "home.favorites": '.accessibilityIdentifier("home.favorites")',
            "home.title": '.accessibilityIdentifier("home.title")',
            "home.subtitle": '.accessibilityIdentifier("home.subtitle")',
            "home.description": '.accessibilityIdentifier("home.description")',
            "history.empty.container": '.accessibilityIdentifier(favoritesOnly ? "favorites.empty.container" : "history.empty.container")',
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

        self.assertIn('app.tabBars.buttons["Ustawienia"]', ui_tests)
        self.assertIn("app.descendants(matching: .any)", ui_tests)
        self.assertIn('.accessibilityIdentifier("settings.gemini-section")', root_view)
        self.assertIn("@State private var isGeminiSettingsExpanded = true", root_view)
        gemini_section = root_view.split('Section(L("settings.api_section")) {', 1)[1].split('Section(L("settings.speech_section")) {', 1)[0]
        self.assertIn('DisclosureGroup("Gemini", isExpanded: $isGeminiSettingsExpanded)', gemini_section)
        self.assertIn(".accessibilityElement(children: .contain)", gemini_section)
        self.assertIn('apiKeyField', gemini_section)
        self.assertIn('configuredAPIKeyField(', root_view)
        self.assertIn('let apiKey = element(identifier: "settings.api-key")', ui_tests)
        main_screen_test = ui_tests.split("func testGlowneEkranyMajaDostepneKontrolki()", 1)[1].split("\n    @available", 1)[0]
        self.assertIn("scrollToHittable(geminiDisclosure)", main_screen_test)
        self.assertIn("geminiDisclosure.tap()", main_screen_test)
        self.assertIn('element(identifier: "settings.gemini-section")', main_screen_test)
        self.assertEqual(main_screen_test.count("scrollToHittable(apiKey, attempts: 16)"), 2)
        self.assertIn("XCTAssertEqual(apiKey.elementType, .secureTextField,", main_screen_test)
        self.assertIn("apiKey.waitForExistence(timeout: 5)", main_screen_test)
        self.assertIn("AX controls (type/id only):", main_screen_test)
        self.assertIn("SecureField metadata (type/id only):", main_screen_test)
        self.assertIn("geminiDisclosure.value", main_screen_test)
        self.assertIn("disclosureValue as? NSNumber", main_screen_test)
        self.assertIn('contains((disclosureValue as? String)?.lowercased() ?? "")', main_screen_test)
        self.assertNotIn("geminiDisclosure.label", main_screen_test)
        self.assertIn("Disclosure(type/id/reports-expanded):", main_screen_test)
        self.assertIn("$0.elementType.rawValue)/\\($0.identifier)", main_screen_test)
        self.assertLess(
            main_screen_test.index("apiKey.waitForExistence(timeout: 5)"),
            main_screen_test.index("scrollToHittable(apiKey, attempts: 16)"),
        )
        self.assertLess(
            main_screen_test.rindex("scrollToHittable(apiKey, attempts: 16)"),
            main_screen_test.index('XCTAssertTrue(apiKey.waitForExistence(timeout: 5), "Gemini section did not restore'),
        )
        self.assertNotIn("geminiCollapsed", main_screen_test)
        self.assertNotIn("geminiExpanded", main_screen_test)
        self.assertNotIn('app.buttons["Gemini"]', main_screen_test)
        run_all_test = ui_tests.split("func testRunAllDiagnosticsButtonExecutesAllChecks()", 1)[1].split("\n    func ", 1)[0]
        self.assertLess(
            run_all_test.index("scrollToHittable(microphoneStatus, attempts: 16)"),
            run_all_test.index("run.tap()"),
        )
        self.assertLess(
            run_all_test.index("run.tap()"),
            run_all_test.index("scrollToHittable(microphoneStatusAfterRun, attempts: 16)"),
        )
        self.assertIn('XCTAssertNotEqual(\n            microphoneStatusAfterRun.label,\n            "Nie testowano"', run_all_test)
        self.assertIn('XCTAssertNotEqual(\n            microphoneStatusAfterRun.label,\n            "Test trwa"', run_all_test)
        self.assertIn("let microphoneFinished = XCTNSPredicateExpectation(predicate: finished, object: microphoneStatusAfterRun)", run_all_test)
        self.assertIn("XCTWaiter.wait(for: [microphoneFinished], timeout: 5)", run_all_test)
        self.assertIn("AX controls (type/id only):", main_screen_test)
        self.assertIn("$0.elementType.rawValue)/\\($0.identifier)", main_screen_test)
        self.assertNotIn("let microphoneExpectation", run_all_test)
        self.assertIn("XCTAssertTrue(run.isEnabled", run_all_test)
        self.assertIn("UI_TEST_DIAGNOSTIC_ACCESSIBILITY", run_all_test)
        self.assertIn('if identifier == "diagnostics.phone-camera.test.status" {', run_all_test)
        self.assertIn("scrollBackToHittable(status, attempts: 16)", run_all_test)
        status_loop = run_all_test.split("for identifier in [", 1)[1].split('XCTAssertEqual(app.alerts.count', 1)[0]
        self.assertIn('XCTAssertNotEqual(statusLabel, "Nie testowano", identifier)', status_loop)
        self.assertIn('XCTAssertNotEqual(statusLabel, "Test trwa",', status_loop)
        self.assertNotIn("XCTWaiter.wait(for: [expectation], timeout: 5)", status_loop)
        toggle_test = ui_tests.split("func testSystemInstructionToggleIsAccessibleAndResetActionIsGone()", 1)[1].split("\n    func ", 1)[0]
        toggle_tap = 'toggle.coordinate(withNormalizedOffset: CGVector(dx: 0.88, dy: 0.5)).tap()'
        self.assertEqual(toggle_test.count(toggle_tap), 2)
        self.assertIn("current=\\(String(describing: toggle.value))", toggle_test)
        self.assertIn("isHittable=\\(toggle.isHittable)", toggle_test)

        self.assertIn(
            "try app.performAccessibilityAudit { issue in",
            ui_tests,
            "The complete Apple accessibility audit must remain enabled.",
        )
        self.assertIn("findings.append(", ui_tests)
        self.assertIn(".accessibilityLabel(Text(title))", root_view)
        self.assertIn(".foregroundStyle(.primary)", root_view)
        self.assertIn("issue.detailedDescription", ui_tests)
        self.assertIn("element.label", ui_tests)
        self.assertIn("element.frame", ui_tests)
        self.assertIn("return true", ui_tests, "The audit handler must collect each finding, not discard the audit.")
        self.assertIn("XCTAssertTrue(findings.isEmpty", ui_tests, "Any collected audit finding must still fail the test.")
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

    def test_largest_dynamic_type_test_measures_real_title_growth(self) -> None:
        ui_tests = (ROOT / "Apple/UITests/AccessibilityAuditTests.swift").read_text(encoding="utf-8")
        self.assertIn('let standardTitle = element(identifier: "home.title")', ui_tests)
        self.assertIn("let standardTitleHeight = standardTitle.frame.height", ui_tests)
        self.assertIn('let largeTitle = element(identifier: "home.title")', ui_tests)
        self.assertIn("XCTAssertGreaterThan(largeTitle.frame.height, standardTitleHeight)", ui_tests)

    def test_home_header_exposes_scalable_text_as_separate_accessibility_elements(self) -> None:
        root_view = (ROOT / "Apple/Sources/App/RootView.swift").read_text(encoding="utf-8")
        ui_tests = (ROOT / "Apple/UITests/AccessibilityAuditTests.swift").read_text(encoding="utf-8")
        header = root_view.split("VStack(alignment: .leading, spacing: 8) {", 1)[1].split("if let notice", 1)[0]

        self.assertNotIn(".accessibilityElement(children: .ignore)", header)
        self.assertIn(".accessibilityAddTraits(.isHeader)", header)
        for identifier in ("home.title", "home.subtitle", "home.description"):
            with self.subTest(identifier=identifier):
                self.assertIn(f'.accessibilityIdentifier("{identifier}")', header)
                self.assertIn(f'"{identifier}"', ui_tests)



class MetaRegistrationResetContractTests(unittest.TestCase):
    def test_registration_updates_clear_stale_camera_permission(self) -> None:
        controller = (ROOT / "Apple/Sources/Services/MetaWearablesController.swift").read_text(encoding="utf-8")
        self.assertIn("self?.updateRegistrationState(state)", controller)
        self.assertIn("updateRegistrationState(wearables.registrationState)", controller)
        self.assertIn("private func updateRegistrationState(_ state: RegistrationState)", controller)
        self.assertIn("hasCameraPermission = false", controller)
        self.assertIn("hasCheckedCameraPermission = false", controller)

    def test_already_registered_response_synchronizes_state_without_unregistering(self) -> None:
        controller = (ROOT / "Apple/Sources/Services/MetaWearablesController.swift").read_text(encoding="utf-8")
        registration = controller.split("func startRegistration() async throws", 1)[1].split(
            "func startUnregistration()", 1
        )[0]

        self.assertIn("if wearables.registrationState == .registered", registration)
        self.assertIn("catch let error as RegistrationError where error == .alreadyRegistered", registration)
        self.assertGreaterEqual(registration.count("updateRegistrationState(.registered)"), 2)
        self.assertNotIn("startUnregistration()", registration)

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

    def test_ios_local_tts_settings_hide_native_voice_catalog(self) -> None:
        root_view = (ROOT / "Apple/Sources/App/RootView.swift").read_text(encoding="utf-8")
        settings = root_view.split("private struct SettingsView: View", 1)[1].split("private struct CallView: View", 1)[0]
        self.assertNotIn("AVSpeechSynthesisVoice.speechVoices()", settings)
        self.assertNotIn("localSystemTtsVoicesForSelectedLanguage", settings)
        self.assertNotIn('L("settings.local_tts_voice")', settings)
        self.assertNotIn("settings.local_tts_catalog", settings)
        app_model = (ROOT / "Apple/Sources/App/AppModel.swift").read_text(encoding="utf-8")
        transcript_speaker = (ROOT / "Apple/Sources/Services/LocalTranscriptSpeaker.swift").read_text(encoding="utf-8")
        self.assertIn("preferredVoiceIdentifier: settings.localTtsVoiceIdentifier", app_model)
        self.assertIn("utterance.voice = selectedVoice", transcript_speaker)


class MetaAuthorCreditContractTests(unittest.TestCase):
    def test_settings_remove_author_and_meta_contact_blocks(self) -> None:
        root_view = (ROOT / "Apple/Sources/App/RootView.swift").read_text(encoding="utf-8")
        settings = root_view.split('Section(L("settings.about_section")) {', 1)[1].split(".id(localizationRevision)", 1)[0]
        self.assertNotIn("Paulina Gajoch", settings)
        self.assertNotIn("paulinagajoch@gmail.com", settings)
        self.assertNotIn("Tadeusz Rogowski", settings)
        self.assertNotIn("Ray-Ban Meta", settings)
        self.assertNotIn("screenreaders@gmail.com", settings)
        self.assertIn('Text("Kazimierz Parzych")', settings)


class MetaGlassesUpdateRecoveryContractTests(unittest.TestCase):
    def test_update_required_session_error_offers_user_initiated_meta_ai_update(self) -> None:
        controller = (ROOT / "Apple/Sources/Services/MetaWearablesController.swift").read_text(encoding="utf-8")
        root_view = (ROOT / "Apple/Sources/App/RootView.swift").read_text(encoding="utf-8")
        policy = (ROOT / "Apple/Sources/Core/MetaConnectionDiagnosticPolicy.swift").read_text(encoding="utf-8")

        self.assertIn('case .datAppOnTheGlassesUpdateRequired: "session_glasses_app_update_required"', controller)
        self.assertIn("isGlassesAppUpdateRequired = error == .datAppOnTheGlassesUpdateRequired", controller)
        self.assertIn("func openGlassesAppUpdate() async throws", controller)
        self.assertIn("try await wearables.openDATGlassesAppUpdate()", controller)
        self.assertIn("sessionStartOutcome == .glassesAppUpdateRequired", controller)
        self.assertIn('case .glassesAppUpdateRequired: "session_glasses_app_update_required"', controller)
        self.assertIn('case glassesAppUpdateRequired = "glasses_app_update_required"', policy)
        self.assertIn('if controller.isGlassesAppUpdateRequired {', root_view)
        self.assertIn('Button(L("settings.meta_app_update_open"))', root_view)
        self.assertIn("model.openMetaGlassesAppUpdate()", root_view)
        self.assertIn("model.metaWearables.isGlassesAppUpdateRequired", root_view)
        self.assertIn('"settings.meta_app_update_open" = "Otwórz aktualizację aplikacji na okularach w Meta AI";',
                      (ROOT / "Apple/Resources/pl.lproj/Localizable.strings").read_text(encoding="utf-8"))
        for resource in (ROOT / "Apple/Resources").glob("*.lproj/Localizable.strings"):
            localized_strings = resource.read_text(encoding="utf-8")
            self.assertIn('"settings.meta_app_update_required" = ', localized_strings, str(resource))
            self.assertIn('"settings.meta_app_update_open" = ', localized_strings, str(resource))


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
        self.assertIn('L("settings.meta_connection_test")', root_view)
        self.assertIn('L("settings.meta_registration_start")', root_view)
        polish = (ROOT / "Apple/Resources/pl.lproj/Localizable.strings").read_text(encoding="utf-8")
        self.assertIn('"settings.meta_registration_hint" = "Otwiera Meta AI, aby zarejestrować Vena AI, a następnie wraca do tej aplikacji.";', polish)
        self.assertIn('"settings.camera_source_auto_info" = "Gdy opcja jest włączona, Vena AI czeka na ustalenie stanu okularów, wybiera połączone okulary, a w przeciwnym razie używa aparatu iPhone’a.";', polish)
        french = (ROOT / "Apple/Resources/fr.lproj/Localizable.strings").read_text(encoding="utf-8")
        self.assertIn('"settings.meta_registration_start" = "Zarejestruj Vena AI w Meta AI";', polish)
        self.assertIn('"settings.meta_registration_start" = "Inscrire Vena AI auprès de Meta AI";', french)
        self.assertIn('L("settings.meta_detected")', root_view)
        self.assertIn('L("meta.detection_unknown")', root_view)


class GeminiTranscriptPreferenceContractTests(unittest.TestCase):
    def test_history_and_favorites_navigation_follow_saved_preference(self) -> None:
        root_view = (ROOT / "Apple/Sources/App/RootView.swift").read_text(encoding="utf-8")
        gate_start = root_view.index("if model.settings.conversationTranscriptionEnabled {")
        history = root_view.index("HistoryView(favoritesOnly: false)", gate_start)
        favorites = root_view.index("HistoryView(favoritesOnly: true)", history)
        gate_end = root_view.index("#if os(iOS)", favorites)
        gated_navigation = root_view[gate_start:gate_end]

        self.assertIn('"home.history"', gated_navigation)
        self.assertIn('"home.favorites"', gated_navigation)
        self.assertIn(
            'Toggle(L("settings.conversation_transcription"), isOn: $draft.conversationTranscriptionEnabled)',
            root_view,
        )
        self.assertIn('await model.saveSettings(newValue)', root_view)

    def test_history_off_pops_existing_history_stack_without_ending_the_call(self) -> None:
        root_view = (ROOT / "Apple/Sources/App/RootView.swift").read_text(encoding="utf-8")
        self.assertIn("NavigationLink(value: HomeRoute.history)", root_view)
        self.assertIn("NavigationLink(value: HomeRoute.favorites)", root_view)
        toggle = root_view.split(".onChange(of: model.settings.conversationTranscriptionEnabled)", 1)[1].split(".alert(", 1)[0]
        self.assertIn("homeNavigationPath.contains", toggle)
        self.assertIn("homeNavigationPath.removeAll()", toggle)
        self.assertNotIn("endConversation()", toggle)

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


class PortableArchiveParityContractTests(unittest.TestCase):
    def test_ios_import_merges_history_and_matches_android_archive_guards(self) -> None:
        app_model = (ROOT / "Apple/Sources/App/AppModel.swift").read_text(encoding="utf-8")
        store = (ROOT / "Apple/Sources/Core/ConversationStore.swift").read_text(encoding="utf-8")
        models = (ROOT / "Apple/Sources/Core/Models.swift").read_text(encoding="utf-8")

        self.assertIn("store.mergeImported(archive.conversations)", app_model)
        self.assertNotIn("store.save(archive.conversations)", app_model)
        merge_start = store.index("func mergeImported(_ imported: [Conversation])")
        merge_end = store.index("\n    func importArchive", merge_start)
        merge_body = store[merge_start:merge_end]
        self.assertIn("try load()", merge_body)
        self.assertIn("existingIDs.insert($0.id).inserted", merge_body)
        self.assertIn("try save(merged)", merge_body)
        core_header = (ROOT / "core/archive/include/vena_archive_policy.h").read_text(encoding="utf-8")
        core_source = (ROOT / "core/archive/vena_archive_policy.c").read_text(encoding="utf-8")
        self.assertIn("ArchiveError.duplicateConversationID", models)
        self.assertIn("ArchiveError.invalidConversationID", models)
        self.assertIn("vena_archive_validate_conversation", models)
        self.assertIn("VENA_ARCHIVE_INVALID_CONVERSATION_ID", models)
        self.assertIn("VENA_ARCHIVE_INVALID_CONVERSATION_DATE", models)
        self.assertIn("ArchiveError.invalidConversationDate", models)
        self.assertIn("INT64_C(-62135596800000)", core_source)
        self.assertIn("INT64_C(253402300799999)", core_source)
        self.assertIn("vena_archive_validate_conversation", core_header)

        export_start = app_model.index("func exportArchive(")
        export_end = app_model.index("\n    func importArchive(", export_start)
        export_body = app_model[export_start:export_end]
        import_start = app_model.index("func importArchive(")
        import_end = app_model.index("\n    private var localizedVoiceSampleText", import_start)
        import_body = app_model[import_start:import_end]
        self.assertIn("windowsCameraId: settings.windowsCameraId", export_body)
        self.assertIn("friendlyCaptureNames: settings.friendlyCaptureNames", export_body)
        self.assertIn("captureNameDateTime: settings.captureNameDateTime", export_body)
        self.assertIn("importedSettings.windowsCameraId = archive.settings.windowsCameraId", import_body)
        self.assertIn("importedSettings.friendlyCaptureNames = archive.settings.friendlyCaptureNames", import_body)
        self.assertIn("importedSettings.captureNameDateTime = archive.settings.captureNameDateTime", import_body)


class CameraQualitySeparationContractTests(unittest.TestCase):
    def test_phone_and_meta_settings_feed_their_own_camera_callers(self) -> None:
        root_view = (ROOT / "Apple/Sources/App/RootView.swift").read_text(encoding="utf-8")
        app_model = (ROOT / "Apple/Sources/App/AppModel.swift").read_text(encoding="utf-8")

        self.assertIn("selection: $draft.phoneCameraFrameQuality", root_view)
        self.assertIn("selection: $draft.metaCameraFrameQuality", root_view)
        self.assertIn("quality: settings.phoneCameraFrameQuality", app_model)
        self.assertIn("quality: settings.metaCameraFrameQuality", app_model)


class CallTextMessageParityContractTests(unittest.TestCase):
    def test_ios_call_has_accessible_composer_and_sends_through_live_transport(self) -> None:
        app_model = (ROOT / "Apple/Sources/App/AppModel.swift").read_text(encoding="utf-8")
        root_view = (ROOT / "Apple/Sources/App/RootView.swift").read_text(encoding="utf-8")
        locales = sorted((ROOT / "Apple/Resources").glob("*.lproj/Localizable.strings"))

        self.assertIn("func sendTextMessage(_ text: String) async -> Bool", app_model)
        send_start = app_model.index("func sendTextMessage(_ text: String) async -> Bool")
        send_end = app_model.index("\n    func ", send_start + 1)
        send_body = app_model[send_start:send_end]
        self.assertIn("guard !message.isEmpty, callState == .connected else {", send_body)
        self.assertIn("try await transport.sendText(message)", send_body)
        self.assertIn("appendTranscript(gemini: false, text: message)", send_body)
        self.assertIn("func setComposingMessage(_ composing: Bool) async", app_model)

        self.assertIn('TextField(L("call.message_hint"), text: $messageDraft)', root_view)
        self.assertIn('Button(L("call.message_send"))', root_view)
        self.assertIn("let message = messageDraft", root_view)
        self.assertIn("model.sendTextMessage(message)", root_view)
        self.assertIn('accessibilityIdentifier("call.message.field")', root_view)
        self.assertIn('accessibilityIdentifier("call.message.send")', root_view)
        self.assertIn("model.setComposingMessage", root_view)

        required_keys = (
            '"call.message_title"',
            '"call.message_hint"',
            '"call.message_send"',
            '"call.message_error"',
            '"history.share"',
        )
        self.assertEqual(len(locales), 14)
        for path in locales:
            text = path.read_text(encoding="utf-8")
            for key in required_keys:
                self.assertEqual(text.count(key), 1, f"{path} must define {key} exactly once")
                self.assertRegex(text, rf'(?m)^\s*{re.escape(key)}\s*=\s*".*";$')


class ConversationShareParityContractTests(unittest.TestCase):
    def test_ios_history_shares_the_full_transcript_with_speaker_labels(self) -> None:
        app_model = (ROOT / "Apple/Sources/App/AppModel.swift").read_text(encoding="utf-8")
        root_view = (ROOT / "Apple/Sources/App/RootView.swift").read_text(encoding="utf-8")
        formatter_path = ROOT / "Apple/Sources/Core/ConversationShareFormatter.swift"
        self.assertTrue(formatter_path.is_file(), "The shared conversation formatter is missing")
        formatter = formatter_path.read_text(encoding="utf-8")
        locales = sorted((ROOT / "Apple/Resources").glob("*.lproj/Localizable.strings"))

        self.assertIn("ConversationShareFormatter.format(", app_model)
        self.assertIn("transcript: conversation.transcript", app_model)
        transcript_view = root_view.split("private struct TranscriptView: View {", 1)[1].split(
            "private struct SettingsView: View {", 1
        )[0]
        self.assertIn("ShareLink(item: model.shareableConversationText(conversation))", transcript_view)
        self.assertIn('L("history.share")', transcript_view)
        self.assertIn("transcript.map", formatter)
        self.assertIn("userLabel", formatter)
        self.assertIn("geminiLabel", formatter)

        self.assertEqual(len(locales), 14)
        for path in locales:
            self.assertIn('"history.share"', path.read_text(encoding="utf-8"), str(path))


class XcodeGenTestFixtureResourceContractTests(unittest.TestCase):
    def test_ios_meta_unit_fixtures_are_in_the_target_copy_resources_phase(self) -> None:
        project = (ROOT / "Apple/project.yml").read_text(encoding="utf-8")
        target = project.split("  Proactiview-iOS-MetaTests:\n", 1)[1].split(
            "\n  Proactiview-iOS-MetaUITests:", 1
        )[0]

        self.assertIn("sources:\n", target)
        self.assertIn("path: ../core/live/tests/api_key_failover_policy_cases.csv", target)
        self.assertIn("path: ../core/live/tests/video_model_policy_cases.csv", target)
        self.assertEqual(target.count("buildPhase: resources"), 3)
        self.assertNotIn("\n    resources:\n", target)


class SharedArchiveCoreBindingTests(unittest.TestCase):
    def test_xcodegen_exposes_shared_c_headers_to_native_compilation(self) -> None:
        xcodegen = (ROOT / "Apple/project.yml").read_text(encoding="utf-8")
        live_source = (ROOT / "core/live/vena_live_frame_rate_policy.c").read_text(encoding="utf-8")
        self.assertIn(
            'HEADER_SEARCH_PATHS: "$(inherited) $(SRCROOT)/../core/archive/include $(SRCROOT)/../core/live/include"',
            xcodegen,
        )
        self.assertIn('#include "vena_live_frame_rate_policy.h"', live_source)
        self.assertTrue((ROOT / "core/live/include/vena_live_frame_rate_policy.h").is_file())

    def test_swift_api_key_parser_uses_the_portable_settings_shared_validator(self) -> None:
        parser = (ROOT / "Apple/Sources/Services/GeminiAPIKeyFileParser.swift").read_text(encoding="utf-8")
        apple_model = (ROOT / "Apple/Sources/Core/Models.swift").read_text(encoding="utf-8")
        self.assertNotIn("import VenaArchiveCore", parser)
        self.assertIn("PortableSettings.isValidAPIKey(key)", parser)
        self.assertIn("static func isValidAPIKey(_ value: String)", apple_model)
        self.assertNotIn("private static func isValidAPIKey(_ value: String)", apple_model)
        self.assertIn("vena_archive_api_key_valid", apple_model)

    def test_android_and_apple_archive_callers_use_one_c_policy_source(self) -> None:
        core_header = (ROOT / "core/archive/include/vena_archive_policy.h").read_text(encoding="utf-8")
        core_source = (ROOT / "core/archive/vena_archive_policy.c").read_text(encoding="utf-8")
        module_map = (ROOT / "core/archive/include/module.modulemap").read_text(encoding="utf-8")
        android_model = (ROOT / "app/src/main/java/pl/proactivelive/app/PortableBackup.java").read_text(encoding="utf-8")
        android_binding = (ROOT / "app/src/main/java/pl/proactivelive/app/PortableArchiveNative.java").read_text(encoding="utf-8")
        apple_model = (ROOT / "Apple/Sources/Core/Models.swift").read_text(encoding="utf-8")
        android_cmake = ROOT / "app/src/main/cpp/CMakeLists.txt"
        xcodegen = (ROOT / "Apple/project.yml").read_text(encoding="utf-8")

        self.assertIn("vena_archive_validate_conversations", core_header)
        self.assertIn("vena_archive_validate_conversations", core_source)
        self.assertIn("vena_archive_language_supported", core_source)
        self.assertIn("vena_archive_api_key_valid", core_source)
        self.assertIn("vena_archive_voice_identifier_valid", core_source)
        self.assertIn("module VenaArchiveCore", module_map)
        self.assertIn("PortableArchiveNative.validateConversations", android_model)
        self.assertIn("PortableArchiveNative.isSupportedLanguageCode", android_model)
        self.assertIn("PortableArchiveNative.isValidApiKey", android_model)
        self.assertIn("PortableArchiveNative.isValidVoiceIdentifier", android_model)
        self.assertIn("System.loadLibrary(\"vena_archive\")", android_binding)
        self.assertIn("nativeValidateConversations", android_binding)
        self.assertIn("nativeIsSupportedLanguage", android_binding)
        self.assertIn("nativeIsValidApiKey", android_binding)
        self.assertIn("nativeIsValidVoiceIdentifier", android_binding)
        self.assertNotIn("LANGUAGES", android_model)
        self.assertNotIn("Set<String> seen", android_model)
        self.assertIn("import VenaArchiveCore", apple_model)
        self.assertIn("vena_archive_validate_conversations", apple_model)
        self.assertIn("vena_archive_language_supported", apple_model)
        self.assertIn("vena_archive_api_key_valid", apple_model)
        self.assertIn("vena_archive_voice_identifier_valid", apple_model)
        self.assertNotIn("Set(conversations.map", apple_model)
        self.assertNotIn("supportedLanguages", apple_model)
        self.assertNotIn("allowedAPIKeyCharacters", apple_model)
        self.assertTrue(android_cmake.is_file())
        self.assertIn("core/archive/vena_archive_policy.c", android_cmake.read_text(encoding="utf-8"))
        self.assertIn("core/archive/vena_archive_policy.c", xcodegen)
        self.assertNotIn("-62135596800000L", android_model)
        self.assertNotIn("-62_135_596_800_000...253_402_300_799_999", apple_model)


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


class DiagnosticProbeContractTests(unittest.TestCase):
    def test_diagnostics_probe_controls_have_translations_in_every_ios_language(self) -> None:
        localizations = sorted((ROOT / "Apple/Resources").glob("*.lproj/Localizable.strings"))
        required_keys = (
            "diagnostics.device_tests",
            "diagnostics.test_button",
            "diagnostics.test.not_run",
            "diagnostics.test.running",
            "diagnostics.test.success",
            "diagnostics.test.failure",
            "diagnostics.test.permission_required",
            "diagnostics.permission_check_failed",
            "diagnostics.test.unavailable",
            "diagnostics.test_safety_note",
            "diagnostics.gemini_test_note",
        )
        self.assertEqual(len(localizations), 14)
        for path in localizations:
            with self.subTest(localization=path.parent.name):
                text = path.read_text(encoding="utf-8")
                for key in required_keys:
                    self.assertRegex(text, rf'(?m)^\s*"{re.escape(key)}"\s*=\s*".+";$')

    def test_diagnostics_screen_runs_three_explicit_live_probes(self) -> None:
        view = (ROOT / "Apple/Sources/App/RootView.swift").read_text(encoding="utf-8")
        app_model = (ROOT / "Apple/Sources/App/AppModel.swift").read_text(encoding="utf-8")

        for method in (
            "runPhoneCameraDiagnostic()",
            "runMicrophoneDiagnostic()",
            "runGeminiConnectionDiagnostic()",
        ):
            with self.subTest(method=method):
                self.assertIn(method, app_model, f"missing production diagnostic probe {method}")
                self.assertIn(method, view, f"Diagnostics does not expose {method}")

        for identifier in (
            "diagnostics.phone-camera.test",
            "diagnostics.microphone.test",
            "diagnostics.gemini.test",
        ):
            with self.subTest(identifier=identifier):
                self.assertIn(f'identifier: "{identifier}"', view)
        self.assertIn(".accessibilityIdentifier(identifier)", view)

        self.assertIn("isDeviceDiagnosticRunning", app_model)
        self.assertIn(".permissionRequired", app_model)
        self.assertIn("camera.start(", app_model)
        self.assertIn("LiveAudioEngine(", app_model)
        self.assertIn("GeminiLiveTransport()", app_model)
        self.assertIn("case .connected", app_model)

    def test_system_permission_status_refreshes_after_return_without_prompting(self) -> None:
        view = (ROOT / "Apple/Sources/App/RootView.swift").read_text(encoding="utf-8")
        diagnostics = view.split("private struct DiagnosticsView", 1)[1].split("private struct", 1)[0]

        self.assertIn("refreshSystemPermissionStatuses()", diagnostics)
        self.assertIn(".onAppear", diagnostics)
        self.assertIn("onChange(of: scenePhase)", diagnostics)
        self.assertIn("if phase == .active", diagnostics)
        self.assertIn("AVCaptureDevice.authorizationStatus(for: .video)", diagnostics)
        self.assertIn("AVAudioSession.sharedInstance().recordPermission", diagnostics)
        self.assertNotIn("requestAccess(for: .video)", diagnostics)
        self.assertNotIn("requestRecordPermission()", diagnostics)

    def test_permission_lookup_failure_is_not_saved_as_a_permanent_meta_error(self) -> None:
        controller = (ROOT / "Apple/Sources/Services/MetaWearablesController.swift").read_text(encoding="utf-8")
        lookup = controller.split("func checkCameraPermission() async -> Bool {", 1)[1].split(
            "private func checkCameraPermissionForDiagnostic", 1
        )[0]
        monitoring = controller.split("func startMonitoring()", 1)[1].split("func startRegistration()", 1)[0]

        self.assertNotIn("lastError = error.localizedDescription", lookup)
        self.assertIn("cameraPermissionCheckFailed", lookup)
        self.assertNotIn("lastError == nil", monitoring)

    def test_meta_permission_query_failure_has_distinct_current_status(self) -> None:
        view = (ROOT / "Apple/Sources/App/RootView.swift").read_text(encoding="utf-8")
        controller = (ROOT / "Apple/Sources/Services/MetaWearablesController.swift").read_text(encoding="utf-8")
        permission_status = view.split("private func metaCameraPermissionStatus", 1)[1].split(
            "private func metaDiagnosticMessageKey", 1
        )[0]
        diagnostic_lookup = controller.split("private func checkCameraPermissionForDiagnostic", 1)[1].split(
            "func requestCameraPermission", 1
        )[0]
        failure_path = diagnostic_lookup.split("} catch {", 1)[1]

        self.assertIn("controller.cameraPermissionCheckFailed", permission_status)
        self.assertIn('L("diagnostics.permission_check_failed")', permission_status)
        self.assertIn('lastConnectionDiagnosticErrorCode = "camera_permission_query_failed"', failure_path)
        self.assertNotIn("lastError = error.localizedDescription", diagnostic_lookup)

    def test_frame_rate_policy_matches_gemini_live_limit_at_both_camera_sources(self) -> None:
        policy_path = ROOT / "Apple/Sources/Core/GeminiLiveFrameRatePolicy.swift"
        self.assertTrue(policy_path.is_file(), "missing tested Gemini Live frame-rate policy")
        if not policy_path.is_file():
            return
        policy = policy_path.read_text(encoding="utf-8")
        meta = (ROOT / "Apple/Sources/Services/MetaWearablesController.swift").read_text(encoding="utf-8")
        phone = (ROOT / "Apple/Sources/Services/LiveCameraController.swift").read_text(encoding="utf-8")
        transport = (ROOT / "Apple/Sources/Services/GeminiLiveTransport.swift").read_text(encoding="utf-8")

        self.assertIn("maximumFramesPerSecond = Int(vena_live_frame_rate_maximum_fps())", policy)
        self.assertIn("minimumFrameInterval", policy)
        self.assertIn("return UINT32_C(1);", (ROOT / "core/live/vena_live_frame_rate_policy.c").read_text(encoding="utf-8"))
        self.assertIn("GeminiLiveFrameRatePolicy.canPublish", meta)
        self.assertIn("GeminiLiveFrameRatePolicy.canPublish", phone)
        self.assertIn("GeminiLiveFrameRatePolicy.canPublish", transport)
        self.assertIn("lastVideoFrameUptime", transport)
        self.assertIn('if item.kind == "wideo"', transport)

        meta_publish = meta.split(
            "private func publishFrame(_ data: Data, generation: UInt64)", 1
        )[1].split("private func handleUnexpectedSessionStop", 1)[0]
        meta_policy = meta_publish.index("GeminiLiveFrameRatePolicy.canPublish")
        meta_timestamp = meta_publish.index("lastPublishedFrameUptime = uptime")
        meta_handler = meta_publish.index("frameHandler?(data)")
        self.assertLess(meta_policy, meta_timestamp)
        self.assertLess(meta_timestamp, meta_handler)

        phone_capture = phone.split("func captureOutput(", 1)[1].split("\n    private func", 1)[0]
        phone_policy = phone_capture.index("GeminiLiveFrameRatePolicy.canPublish")
        phone_timestamp = phone_capture.index("lastFrameUptime = uptime")
        self.assertLess(phone_policy, phone_timestamp)

        transport_drain = transport.split("private func drainMediaQueue(generation: Int)", 1)[1].split(
            "private func clearMediaQueue", 1
        )[0]
        transport_policy = transport_drain.index("GeminiLiveFrameRatePolicy.canPublish")
        transport_send = transport_drain.index("try await send(item.data)")
        transport_timestamp = transport_drain.index("lastVideoFrameUptime = ProcessInfo.processInfo.systemUptime")
        self.assertLess(transport_policy, transport_send)
        self.assertLess(transport_send, transport_timestamp)


if __name__ == "__main__":
    unittest.main()
