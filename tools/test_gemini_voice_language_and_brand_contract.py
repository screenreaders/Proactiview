from pathlib import Path
import unittest

ROOT = Path(__file__).resolve().parents[1]


class GeminiVoiceLanguageAndBrandContractTests(unittest.TestCase):
    def test_android_filters_voice_catalog_to_app_language_and_uses_selected_voice(self):
        activity = (ROOT / "app/src/main/java/pl/proactivelive/app/MainActivity.java").read_text(encoding="utf-8")
        voices = (ROOT / "app/src/main/java/pl/proactivelive/app/GeminiVoices.java").read_text(encoding="utf-8")
        self.assertIn("GeminiVoices.filterToLanguage(", activity)
        self.assertIn("Locale.forLanguageTag(getString(R.string.prompt_language))", activity)
        self.assertIn("voicePreview.play(id, key, voiceSampleText(), useDemo", activity)
        self.assertIn('return isMetaVariant() ? sample.replace("Proactiview", getString(R.string.app_name)) : sample;', activity)
        self.assertIn("Locale.forLanguageTag(tag).getLanguage()", voices)
        self.assertIn("voiceName", (ROOT / "app/src/main/java/pl/proactivelive/app/GeminiLive.java").read_text(encoding="utf-8"))

    def test_ios_filters_remote_catalog_to_selected_language_and_uses_selected_voice(self):
        app_model = (ROOT / "Apple/Sources/App/AppModel.swift").read_text(encoding="utf-8")
        voice_service = (ROOT / "Apple/Sources/Services/GeminiVoiceService.swift").read_text(encoding="utf-8")
        self.assertIn("GeminiVoiceService.voices(apiKey: key, locale: Locale(identifier: code))", app_model)
        self.assertIn("voiceName: settings.voiceName", app_model)
        self.assertIn("sampleText: localizedVoiceSampleText", app_model)
        self.assertIn('return localized.replacingOccurrences(of: "Proactiview", with: displayName)', app_model)
        self.assertIn("locale.language.languageCode?.identifier", voice_service)
        self.assertIn("tag).language.languageCode?.identifier == language", voice_service)
        self.assertIn('object(forInfoDictionaryKey: "CFBundleDisplayName")', app_model)

    def test_meta_targets_expose_vena_ai_display_name(self):
        android_meta = (ROOT / "app/src/meta/res/values/strings.xml").read_text(encoding="utf-8")
        apple_project = (ROOT / "Apple/project.yml").read_text(encoding="utf-8")
        self.assertIn(">Vena AI</string>", android_meta)
        self.assertIn("CFBundleDisplayName: Vena AI", apple_project)


if __name__ == "__main__":
    unittest.main(verbosity=2)
