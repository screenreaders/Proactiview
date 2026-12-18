from pathlib import Path
import re
import unittest

ROOT = Path(__file__).resolve().parents[1]


class TtsPlaybackParityContractTests(unittest.TestCase):
    def test_local_tts_speed_and_volume_are_saved_and_applied_on_both_platforms(self):
        apple_settings = (ROOT / "Apple/Sources/Core/AppSettings.swift").read_text(encoding="utf-8")
        apple_ui = (ROOT / "Apple/Sources/App/RootView.swift").read_text(encoding="utf-8")
        apple_speaker = (ROOT / "Apple/Sources/Services/LocalTranscriptSpeaker.swift").read_text(encoding="utf-8")
        android_ui = (ROOT / "app/src/main/java/pl/proactivelive/app/MainActivity.java").read_text(encoding="utf-8")
        android_call = (ROOT / "app/src/main/java/pl/proactivelive/app/ActiveCall.java").read_text(encoding="utf-8")
        android_service = (ROOT / "app/src/main/java/pl/proactivelive/app/CallService.java").read_text(encoding="utf-8")
        android_speaker = (ROOT / "app/src/main/java/pl/proactivelive/app/LocalTranscriptSpeaker.java").read_text(encoding="utf-8")

        for field in ("localTtsSpeedPercent", "localTtsVolumePercent"):
            self.assertIn(field, apple_settings)
            self.assertIn(field, apple_ui)
            self.assertIn(field, android_ui)
        self.assertIn("VoicePlaybackSettings localTtsPlaybackSettings", android_call)
        self.assertIn("Slider(value", apple_ui)
        self.assertIn("speechRatePercent: settings.localTtsSpeedPercent", (ROOT / "Apple/Sources/App/AppModel.swift").read_text(encoding="utf-8"))
        self.assertIn("volumePercent: settings.localTtsVolumePercent", (ROOT / "Apple/Sources/App/AppModel.swift").read_text(encoding="utf-8"))
        self.assertIn("utterance.rate", apple_speaker)
        self.assertIn("utterance.volume", apple_speaker)
        self.assertIn("SeekBar speed", android_ui)
        self.assertIn("SeekBar volume", android_ui)
        self.assertIn(".putInt(LOCAL_TTS_SPEED_PREFERENCE, next.localTtsSpeedPercent())", android_ui)
        self.assertIn(".putInt(LOCAL_TTS_VOLUME_PREFERENCE, next.localTtsVolumePercent())", android_ui)
        self.assertIn("VoicePlaybackSettings.fromPercent(", android_ui)
        self.assertIn("playbackSettings, echoProtection", android_ui)
        self.assertIn("playbackSettings,", android_service)
        self.assertIn("localTtsPlaybackSettings", android_call)
        self.assertIn("engine.setSpeechRate(playbackSettings.speedRatio())", android_speaker)
        self.assertIn("KEY_PARAM_VOLUME", android_speaker)
        self.assertIn("playbackSettings.volumeRatio()", android_speaker)

    def test_speed_and_volume_labels_exist_in_every_apple_localization(self):
        required = {
            "settings.local_tts_speed",
            "settings.local_tts_speed_value",
            "settings.local_tts_volume",
            "settings.local_tts_volume_value",
            "settings.local_tts_adjustment_hint",
        }
        localizations = sorted((ROOT / "Apple/Resources").glob("*.lproj/Localizable.strings"))
        self.assertGreater(len(localizations), 0)
        for path in localizations:
            keys = set(re.findall(r'^"([^"\n]+)"\s*=', path.read_text(encoding="utf-8"), re.MULTILINE))
            self.assertTrue(required <= keys, f"{path}: missing {sorted(required - keys)}")


if __name__ == "__main__":
    unittest.main()
