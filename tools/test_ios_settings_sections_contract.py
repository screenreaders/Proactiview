from pathlib import Path
import unittest

ROOT = Path(__file__).resolve().parents[1]
SOURCE = (ROOT / "Apple/Sources/App/RootView.swift").read_text()


class IOSSettingsSectionsContract(unittest.TestCase):
    def test_settings_sections_are_grouped_without_duplicate_data_controls(self):
        expected = [
            'Section(L("settings.speech_section"))',
            'Section(L("settings.models_section"))',
            'Section(L("settings.shortcuts_section"))',
            'Section(L("settings.integrations_section"))',
            'Section(L("settings.about_section"))',
        ]
        settings = SOURCE[SOURCE.index("private struct SettingsView"):]
        positions = [settings.index(item) for item in expected]
        self.assertEqual(positions, sorted(positions))

        integrations_start = settings.index('Section(L("settings.integrations_section"))')
        integrations_end = settings.index("\n            }\n            #endif", integrations_start)
        integrations = settings[integrations_start:integrations_end]
        for control in (
            'Button(L("settings.import"))',
            'Button(L("settings.export"))',
            'Toggle(L("settings.export_api_key")',
        ):
            self.assertEqual(integrations.count(control), 1)

        mac_data_start = settings.index(
            '#if !os(iOS)\n            Section(L("settings.data_section"))'
        )
        mac_data_end = settings.index("\n#endif", mac_data_start)
        mac_data = settings[mac_data_start:mac_data_end]
        for control in (
            'Button(L("settings.import"))',
            'Button(L("settings.export"))',
            'Toggle(L("settings.export_api_key")',
        ):
            self.assertEqual(mac_data.count(control), 1)
        self.assertNotIn('Text(L("settings.data_section"))', settings)

    def test_settings_controls_are_in_the_intended_sections(self):
        settings = SOURCE[SOURCE.index("private struct SettingsView"):]
        speech, models, shortcuts, integrations = (
            settings.index('Section(L("settings.speech_section"))'),
            settings.index('Section(L("settings.models_section"))'),
            settings.index('Section(L("settings.shortcuts_section"))'),
            settings.index('Section(L("settings.integrations_section"))'),
        )
        self.assertLess(speech, settings.index('Toggle(L("settings.conversation_transcription")'))
        self.assertLess(speech, settings.index('Toggle(L("settings.local_tts")'))
        self.assertLess(models, settings.index('TextField(L("settings.greeting")'))
        self.assertLess(models, settings.index('Picker(L("settings.live_model")'))
        self.assertLess(shortcuts, integrations)
        self.assertLess(integrations, settings.index('Section(L("settings.about_section"))'))
        for locale in (ROOT / "Apple/Resources").glob("*.lproj/Localizable.strings"):
            text = locale.read_text()
            for key in ("settings.speech_section", "settings.models_section"):
                self.assertIn(f'"{key}" =', text, f"{locale}: missing {key}")

    def test_dynamic_model_picker_explains_empty_and_refresh_status(self):
        settings = SOURCE[SOURCE.index("private struct SettingsView"):]
        models_start = settings.index('Section(L("settings.models_section"))')
        models_end = settings.index('Section(L("settings.shortcuts_section"))', models_start)
        models = settings[models_start:models_end]
        self.assertIn('Text(L("settings.live_models_empty"))', models)
        self.assertIn('ProgressView(L("settings.live_models_refreshing"))', models)
        self.assertIn('.accessibilityAddTraits(.updatesFrequently)', models)
        self.assertIn('Button(L("settings.api_keys_import"))', settings)
        self.assertIn('appending: true', settings[settings.index('private func saveEnteredAPIKey'):])
        for locale in (ROOT / "Apple/Resources").glob("*.lproj/Localizable.strings"):
            text = locale.read_text()
            for key in ("settings.live_models_empty", "settings.live_models_refreshing"):
                self.assertIn(f'"{key}" =', text, f"{locale}: missing {key}")


if __name__ == "__main__":
    unittest.main()
