#!/usr/bin/env python3
"""Supplemental source contracts for system TTS settings navigation."""

from pathlib import Path
import unittest

ROOT = Path(__file__).resolve().parents[1]
MAIN_ACTIVITY = ROOT / "app/src/main/java/pl/proactivelive/app/MainActivity.java"
PL_STRINGS = ROOT / "app/src/main/res/values-pl/strings.xml"
EN_STRINGS = ROOT / "app/src/main/res/values/strings.xml"


class AndroidTtsSettingsContractTests(unittest.TestCase):
    def test_tts_button_does_not_open_unrelated_accessibility_settings(self) -> None:
        source = MAIN_ACTIVITY.read_text(encoding="utf-8")
        method = source.split("private void openSystemTtsSettings()", 1)[1].split("\n    private ", 1)[0]

        self.assertIn("new Intent(Settings.ACTION_SETTINGS)", method)
        self.assertNotIn("Settings.ACTION_ACCESSIBILITY_SETTINGS", method)

    def test_button_label_and_guidance_name_android_settings_target(self) -> None:
        polish = PL_STRINGS.read_text(encoding="utf-8")
        english = EN_STRINGS.read_text(encoding="utf-8")

        self.assertIn('name="local_tts_system_settings">Otwórz ustawienia Androida', polish)
        self.assertIn('name="local_tts_system_settings">Open Android settings', english)
        self.assertIn("Synteza mowy", polish)
        self.assertIn("Text-to-speech", english)


if __name__ == "__main__":
    unittest.main()
