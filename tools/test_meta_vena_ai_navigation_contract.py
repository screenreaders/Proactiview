#!/usr/bin/env python3
"""Static source contracts for the Proactiview Meta / Vena AI UI."""

from pathlib import Path
import unittest


ROOT = Path(__file__).resolve().parents[1]


class MetaVenaAiNavigationContractTests(unittest.TestCase):
    def test_android_meta_variant_is_branded_without_changing_standard(self) -> None:
        standard = (ROOT / "app/src/main/res/values/strings.xml").read_text(encoding="utf-8")
        meta = (ROOT / "app/src/meta/res/values/strings.xml").read_text(encoding="utf-8")
        gradle = (ROOT / "app/build.gradle").read_text(encoding="utf-8")

        self.assertIn('<string name="app_name" translatable="false">Proactiview</string>', standard)
        self.assertIn('<string name="app_name" translatable="false">Vena AI</string>', meta)
        self.assertNotIn("app_full_name", meta)
        self.assertIn("resValue('bool', 'is_meta_variant', 'false')", gradle)
        self.assertIn("resValue('bool', 'is_meta_variant', 'true')", gradle)
        meta_locales = sorted((ROOT / "app/src/meta/res").glob("values-*/strings.xml"))
        self.assertEqual(len(meta_locales), 0)
        self.assertIn("applicationIdSuffix = '.metatest'", gradle)
        self.assertIn("versionNameSuffix = '-meta-test'", gradle)
        self.assertIn("buildNumber=7", (ROOT / "version.properties").read_text(encoding="utf-8"))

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
        self.assertIn("authorContact()", bodies["showAuthors"])
        self.assertIn("Kazimierz Parzych", android)
        diagnostics = bodies["showDiagnostics"]
        for token in ("hasPermission(Manifest.permission.CAMERA)",
                      "hasPermission(Manifest.permission.RECORD_AUDIO)",
                      "keys.hasKey()", "runMetaConnectionDiagnostic", "diagnostics_connection_not_run"):
            self.assertIn(token, diagnostics, "Android diagnostics must report " + token)

    def test_android_report_has_explicit_allowlist_and_clipboard_action(self) -> None:
        source = (ROOT / "app/src/main/java/pl/proactivelive/app/MainActivity.java").read_text(encoding="utf-8")
        report = source.split("private String buildDiagnosticsReport()", 1)[1].split("private void addMetaPrimaryNavigation", 1)[0]
        for required in ("keys.hasKey()", "diagnostics_connection_not_run", "diagnostics_phone_camera_test_not_run",
                         "diagnostics_microphone_test_not_run", "metaDiagnosticResult", "System.currentTimeMillis()"):
            self.assertIn(required, report)
        for forbidden in ("keys.read", "keys.get", "transcript", "getPrimaryClip", "error.getMessage", "getAll()"):
            self.assertNotIn(forbidden, report)
        copy = source.split("private void copyDiagnosticsReport()", 1)[1].split("private String buildDiagnosticsReport()", 1)[0]
        self.assertIn("clipboard.setPrimaryClip(ClipData.newPlainText", copy)
        self.assertIn("buildDiagnosticsReport()", copy)
        self.assertIn("diagnostics_report_copied", copy)

    def test_diagnostics_localizations_are_complete_and_preserve_arguments(self) -> None:
        import re
        import xml.etree.ElementTree as ET
        resources = ROOT / "app/src/main/res"
        base = {node.attrib["name"]: node.text or "" for node in ET.parse(resources / "values/information.xml").getroot()
                if node.attrib.get("name", "").startswith("diagnostics_")}
        base.update({node.attrib["name"]: node.text or "" for node in ET.parse(resources / "values/diagnostics_export.xml").getroot()})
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
                self.assertEqual(re.findall(r"%\d+\$s", value), re.findall(r"%\d+\$s", values[name]), (str(path), name))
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
            self.assertEqual(len(keys), 28, str(path))
            if expected is None:
                expected = keys
            self.assertEqual(keys, expected, str(path))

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

    def test_apple_meta_display_name_changes_but_package_identity_does_not(self) -> None:
        project = (ROOT / "Apple/project.yml").read_text(encoding="utf-8")
        meta = project.split("  Proactiview-iOS-Meta:\n", 1)[1].split("\n  Proactiview-macOS:", 1)[0]
        self.assertIn("CFBundleDisplayName: Vena AI", meta)
        self.assertIn("PRODUCT_BUNDLE_IDENTIFIER: pl.proactivelive.app.meta", meta)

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
        self.assertIn("contains(\".meta\")", ios)

    def test_ios_diagnostics_report_excludes_secrets_and_transcripts(self) -> None:
        ios = (ROOT / "Apple/Sources/App/RootView.swift").read_text(encoding="utf-8")
        report = ios.split("private func copyDiagnosticReport()", 1)[1].split("private struct CallView", 1)[0]
        self.assertIn("UIPasteboard.general.string", report)
        self.assertIn("diagnostics.gemini_not_tested", report)
        self.assertIn("apiKeyConfigured", report)
        self.assertNotIn("keyStore.read", report)
        self.assertNotIn("liveTranscript", report)
        self.assertNotIn("conversation.transcript", report)

    def test_key_and_transcription_storage_remain_protected(self) -> None:
        activity = (ROOT / "app/src/main/java/pl/proactivelive/app/MainActivity.java").read_text(encoding="utf-8")
        key_store = (ROOT / "app/src/main/java/pl/proactivelive/app/ApiKeyStore.java").read_text(encoding="utf-8")
        root_view = (ROOT / "Apple/Sources/App/RootView.swift").read_text(encoding="utf-8")
        key_section = activity.split("private void showSettings", 1)[1].split("private void", 1)[0]

        self.assertLess(key_section.index("R.string.api_settings"), key_section.index("keyEditor()"))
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


if __name__ == "__main__":
    unittest.main()
