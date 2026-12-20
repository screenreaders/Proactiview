import unittest
from pathlib import Path


ROOT = Path(__file__).resolve().parents[1]
MAIN_ACTIVITY = ROOT / "app/src/main/java/pl/proactivelive/app/MainActivity.java"


class SettingsSectionsContractTests(unittest.TestCase):
    def test_settings_sections_are_accessible_and_in_requested_order(self):
        source = MAIN_ACTIVITY.read_text(encoding="utf-8")
        screen = source.split("private void showSettings(", 1)[1].split(
            "private void showLocalTtsCatalog(", 1
        )[0]
        expected = [
            "models",
            "speech",
            "conversation",
            "camera",
            "gestures",
            "photos",
            "backup",
            "about",
        ]
        positions = [
            screen.find(f"heading(R.string.settings_section_{name},")
            for name in expected
        ]
        self.assertTrue(all(position >= 0 for position in positions), "A requested Settings section is missing")
        self.assertEqual(positions, sorted(positions))
        self.assertEqual(
            [screen.count(f"heading(R.string.settings_section_{name},") for name in expected],
            [1] * len(expected),
        )

    def test_echo_protection_is_grouped_under_conversation(self):
        source = MAIN_ACTIVITY.read_text(encoding="utf-8")
        screen = source.split("private void showSettings(", 1)[1].split(
            "private void showLocalTtsCatalog(", 1
        )[0]
        conversation = screen.index("heading(R.string.settings_section_conversation,")
        echo = screen.index("CheckBox echoProtection =")
        prompt = screen.index("TextView promptHeading =")
        history = screen.index("Switch recordHistory =")
        camera = screen.index("heading(R.string.settings_section_camera,")

        self.assertLess(conversation, echo)
        self.assertLess(conversation, prompt)
        self.assertLess(conversation, history)
        self.assertLess(history, camera)

    def test_settings_sections_have_english_and_polish_labels(self):
        import xml.etree.ElementTree as ET

        expected = {f"settings_section_{name}" for name in (
            "models", "speech", "conversation", "camera", "gestures", "photos", "backup", "about"
        )}
        resources_dir = ROOT / "app/src/main/res"
        paths = sorted(resources_dir.glob("values*/strings.xml"))
        self.assertEqual(len(paths), 14)
        for path in paths:
            resources = ET.parse(path).getroot()
            names = {node.attrib["name"] for node in resources.findall("string")}
            self.assertTrue(expected <= names, f"Missing section labels in {path}")

    def test_existing_settings_actions_remain_wired(self):
        source = MAIN_ACTIVITY.read_text(encoding="utf-8")
        screen = source.split("private void showSettings(", 1)[1].split(
            "private void showLocalTtsCatalog(", 1
        )[0]
        required = (
            "keyEditor()",
            "addKeyVisibilityControl(content, key)",
            "pasteKey(key)",
            "keys.hasKey() ? View.VISIBLE : View.GONE",
            "chooseVoice(voice, normalizeKey(key.getText()))",
            "showLocalTtsCatalog",
            "historyRecordingEnabled()",
            "requestMetaCameraPermission",
            "cameraQuality.check(",
            "metaCameraQuality.check(",
            "pinConversationShortcut",
            "captureOption(R.string.capture_friendly_names",
            "captureOption(R.string.capture_date_name",
            "this::openCaptures",
            "this::chooseCaptureFolder",
            "pickBackup(IMPORT_BACKUP)",
            "pickBackup(includeKey.isChecked() ? EXPORT_BACKUP_WITH_KEY : EXPORT_BACKUP)",
            "openInBrowser(\"https://aistudio.google.com/billing\")",
            "saveSettings = startFromShortcut ->",
        )
        for action in required:
            self.assertIn(action, screen, f"Existing Settings action was removed: {action}")
        self.assertIn("add(content, version, 6);", screen)
        self.assertNotIn("add(actions, heading(R.string.settings, 18), 6);", screen)


if __name__ == "__main__":
    unittest.main()
