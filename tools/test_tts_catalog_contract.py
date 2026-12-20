#!/usr/bin/env python3
"""Supplemental source contracts for the installed Android TTS catalog."""

from pathlib import Path
import unittest

ROOT = Path(__file__).resolve().parents[1]
MAIN_ACTIVITY = ROOT / "app/src/main/java/pl/proactivelive/app/MainActivity.java"
PL_STRINGS = ROOT / "app/src/main/res/values-pl/strings.xml"
EN_STRINGS = ROOT / "app/src/main/res/values/strings.xml"


class AndroidTtsSettingsContractTests(unittest.TestCase):
    def test_tts_button_does_not_open_unrelated_accessibility_settings(self) -> None:
        source = MAIN_ACTIVITY.read_text(encoding="utf-8")
        catalog = source.split("private void showLocalTtsCatalog()", 1)[1].split("private void showLocalTtsEngines(", 1)[0]

        self.assertIn("showLocalTtsEngines(entries)", catalog)
        self.assertNotIn("Settings.ACTION_ACCESSIBILITY_SETTINGS", catalog)

    def test_button_label_and_guidance_name_android_settings_target(self) -> None:
        polish = PL_STRINGS.read_text(encoding="utf-8")
        english = EN_STRINGS.read_text(encoding="utf-8")

        self.assertIn('name="local_tts_catalog_installed_button">Pokaż zainstalowane głosy systemowe', polish)
        self.assertIn('name="local_tts_catalog_installed_button">Browse installed system voices', english)
        self.assertIn("Synteza mowy", polish)
        self.assertIn("Text-to-speech", english)


if __name__ == "__main__":
    unittest.main()
