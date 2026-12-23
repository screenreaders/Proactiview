#!/usr/bin/env python3
"""Source contracts for Android Vena AI onboarding, diagnostics, authors and local TTS."""

from pathlib import Path
import unittest

ROOT = Path(__file__).resolve().parents[1]
MAIN = ROOT / "app/src/main/java/pl/proactivelive/app/MainActivity.java"
RES = ROOT / "app/src/main/res"


class AndroidVenaAiDiagnosticsAndVoiceContractTests(unittest.TestCase):
    def test_meta_welcome_uses_vena_ai_without_renaming_standard(self):
        source = MAIN.read_text(encoding="utf-8")
        base = (RES / "values/strings.xml").read_text(encoding="utf-8")
        polish = (RES / "values-pl/strings.xml").read_text(encoding="utf-8")
        welcome = source.split("private void showWelcome(", 1)[1].split("private void showHelp(", 1)[0]

        self.assertIn("isMetaVariant() ? R.string.welcome_title_meta : R.string.welcome_title", welcome)
        self.assertIn("Witamy w Vena AI", polish)
        self.assertIn('<string name="welcome_title">Welcome to Proactiview</string>', base)
        self.assertIn('<string name="welcome_title_meta">Welcome to Vena AI</string>', base)

    def test_diagnostics_offers_phone_camera_and_microphone_tests(self):
        source = MAIN.read_text(encoding="utf-8")
        body = source.split("private void showDiagnostics()", 1)[1].split("private void addMetaPrimaryNavigation", 1)[0]

        self.assertIn("R.string.diagnostics_run_phone_camera_test", body)
        self.assertIn("R.string.diagnostics_run_microphone_test", body)
        self.assertIn("runPhoneCameraDiagnostic", body)
        self.assertIn("runMicrophoneDiagnostic", body)
        self.assertIn("diagnosticsCameraSummary", source)
        self.assertIn("diagnosticsMicrophoneSummary", source)

    def test_live_media_reports_queue_acceptance_without_claiming_server_receipt(self):
        gemini = (ROOT / "app/src/main/java/pl/proactivelive/app/GeminiLive.java").read_text(encoding="utf-8")
        diagnostics_path = ROOT / "app/src/main/java/pl/proactivelive/app/MediaDiagnostics.java"
        self.assertTrue(diagnostics_path.is_file(), "The production transfer-metrics recorder is missing.")
        diagnostics = diagnostics_path.read_text(encoding="utf-8")
        information = (RES / "values/information.xml").read_text(encoding="utf-8")
        self.assertIn('sendMedia("video", "image/jpeg", jpeg, jpeg.length)', gemini)
        self.assertIn("onMediaQueued", gemini)
        self.assertIn("recordQueued", diagnostics)
        self.assertIn("Server receipt is not confirmed", information)

    def test_authors_screen_includes_vena_story(self):
        source = MAIN.read_text(encoding="utf-8")
        body = source.split("private void showAuthors()", 1)[1].split("private void showDiagnostics()", 1)[0]
        polish = (RES / "values-pl/information.xml").read_text(encoding="utf-8")
        self.assertIn("R.string.author_vena_story", body)
        self.assertIn("Vena AI wspiera osoby niewidome", polish)

    def test_settings_does_not_repeat_the_author_contact_list(self):
        source = MAIN.read_text(encoding="utf-8")
        self.assertFalse("add(actions, authorContact(), 4);" in source,
                         "Ustawienia nadal wyświetlają stopkę z listą autorów.")
        self.assertFalse("private TextView authorContact()" in source,
                         "Usunięty footer pozostawił martwy helper kontaktów autorów.")

    def test_authors_screen_is_about_project_idea_not_author_list(self):
        source = MAIN.read_text(encoding="utf-8")
        body = source.split("private void showAuthors()", 1)[1].split("private void showDiagnostics()", 1)[0]
        self.assertNotIn("authorContact()", body)
        self.assertNotIn("R.string.settings_author", body)
        self.assertIn("R.string.authors", body)
        self.assertIn("R.string.author_vena_story", body)

    def test_meta_settings_do_not_offer_android_system_settings_shortcut(self):
        source = MAIN.read_text(encoding="utf-8")
        body = source.split("private void showLocalTtsCatalog()", 1)[1].split("private void openSystemTtsSettings()", 1)[0]
        self.assertNotIn("openSystemTtsSettings()", body)

    def test_diagnostics_offers_gemini_connection_check(self):
        source = MAIN.read_text(encoding="utf-8")
        body = source.split("private void showDiagnostics()", 1)[1].split("private void addMetaPrimaryNavigation", 1)[0]
        self.assertIn("diagnostics_run_gemini_test", body)
        self.assertIn("runGeminiConnectionDiagnostic", body)

    def test_gemini_diagnostic_uses_live_setup_and_reentry_resets_only_finished_status(self):
        source = MAIN.read_text(encoding="utf-8")
        method = source.split("private void runGeminiConnectionDiagnostic()", 1)[1].split("private String diagnosticsCameraSummary", 1)[0]
        self.assertIn("GeminiLive.setupDiagnostic", method)
        self.assertNotIn("GeminiVoices.list", method)
        self.assertIn("isGeminiDiagnosticRunning", method)
        self.assertIn("invalidateCompletedGeminiDiagnostic", source)
        self.assertIn("diagnostics_gemini_setup_running", method)
        self.assertIn("R.string.diagnostics_gemini_setup_success", method)
        self.assertNotIn("R.string.call_connected", method)

    def test_voice_picker_respects_each_users_installed_engines_and_voices(self):
        catalog = (ROOT / "app/src/main/java/pl/proactivelive/app/LocalTtsCatalog.java").read_text(encoding="utf-8")
        model = (ROOT / "app/src/main/java/pl/proactivelive/app/InstalledTtsCatalog.java").read_text(encoding="utf-8")
        self.assertIn("getEngines()", catalog)
        self.assertIn("getVoices()", catalog)
        self.assertIn("record EngineCandidate", model)

    def test_android_system_instruction_is_hidden_and_switch_controls_setup(self):
        activity = MAIN.read_text(encoding="utf-8")
        settings = activity.split("private void showSettings(", 1)[1].split("private void showLocalTtsCatalog(", 1)[0]
        start_call = activity.split("private void startCall(", 1)[1].split("private boolean hasPermission", 1)[0]
        self.assertIn("systemPromptEnabled", settings)
        self.assertNotIn("add(content, prompt,", settings)
        self.assertNotIn("R.string.reset_system_prompt", settings)
        self.assertIn("SYSTEM_PROMPT_ENABLED_PREFERENCE", start_call)
        self.assertIn('if (!systemPromptEnabled) instruction = "";', start_call)

    def test_android_user_greeting_is_saved_and_sent_once_after_setup(self):
        activity = MAIN.read_text(encoding="utf-8")
        live = (ROOT / "app/src/main/java/pl/proactivelive/app/GeminiLive.java").read_text(encoding="utf-8")
        settings = activity.split("private void showSettings(", 1)[1].split("private void showLocalTtsCatalog(", 1)[0]
        start_call = activity.split("private void startCall(", 1)[1].split("private boolean hasPermission", 1)[0]
        self.assertIn("EditText greeting", settings)
        self.assertIn("GREETING_PREFERENCE", settings)
        self.assertIn("GREETING_PREFERENCE", start_call)
        self.assertIn("greeting.trim()", live)
        self.assertIn("if (!this.greeting.isEmpty())", live)
        self.assertIn('turns.put(put(json("role", "user")', live)
        self.assertIn("seedHistory = handle == null && initialTurns.length() != 0", live)

    def test_polish_gemini_instruction_uses_only_the_system_prompt_section(self):
        prompt_path = ROOT / "app/src/main/res/raw/gemini_system_instruction_pl.txt"
        self.assertTrue(prompt_path.is_file(), "The requested Polish Gemini system instruction is missing.")
        prompt = prompt_path.read_text(encoding="utf-8")
        source = MAIN.read_text(encoding="utf-8")
        gemini = (ROOT / "app/src/main/java/pl/proactivelive/app/GeminiLive.java").read_text(encoding="utf-8")

        self.assertIn("1. TWOJA TOŻSAMOŚĆ I GŁÓWNE ZADANIE", prompt)
        self.assertIn("30. NADRZĘDNA ZASADA", prompt)
        self.assertNotIn("TRYB WYKONAWCZY", prompt)
        self.assertNotIn("=== PROMPT SYSTEMOWY ===", prompt)
        self.assertNotIn("=== KONIEC PROMPTU SYSTEMOWEGO ===", prompt)
        self.assertIn("R.raw.gemini_system_instruction_pl", source)
        self.assertIn("String defaultPrompt = defaultAssistantInstruction();", source)
        self.assertIn("String instruction = preferences.getString(systemPromptKey(), defaultAssistantInstruction());", source)
        self.assertIn('put(setup, "systemInstruction"', gemini)
        setup_body = gemini.split("static JSONObject setup(", 1)[1].split("private static JSONObject captureTool(", 1)[0]
        self.assertIn('"systemInstruction", json("parts"', setup_body)
        self.assertIn('preferences.getString(systemPromptKey(), defaultAssistantInstruction())', source)
        self.assertNotIn("prompt.setText(defaultAssistantInstruction())", source)

    def test_selected_local_voice_is_saved_and_used_by_the_call(self):
        activity = MAIN.read_text(encoding="utf-8")
        picker = activity.split("private void showLocalTtsVoices(", 1)[1].split("private static boolean keyChanged", 1)[0]
        start_call = activity.split("private void startCall(", 1)[1].split("private boolean hasPermission", 1)[0]
        active_call = (ROOT / "app/src/main/java/pl/proactivelive/app/ActiveCall.java").read_text(encoding="utf-8")
        speaker = (ROOT / "app/src/main/java/pl/proactivelive/app/LocalTranscriptSpeaker.java").read_text(encoding="utf-8")

        self.assertIn("setSingleChoiceItems(rows", picker)
        self.assertIn("LOCAL_TTS_ENGINE_PREFERENCE", picker)
        self.assertIn("LOCAL_TTS_LANGUAGE_PREFERENCE", picker)
        self.assertIn("LOCAL_TTS_VOICE_PREFERENCE", picker)
        self.assertIn("selectedLocalTtsVoice()", start_call)
        self.assertIn("new LocalTtsVoiceSelection", activity)
        self.assertIn("LocalTtsVoiceSelection", active_call)
        self.assertIn("requestedVoice.enginePackageName()", speaker)
        self.assertIn("selectExactOfflineVoice", speaker)

    def test_local_voice_picker_is_engine_language_voice_cascade(self):
        catalog = (ROOT / "app/src/main/java/pl/proactivelive/app/LocalTtsCatalog.java").read_text(encoding="utf-8")
        model = (ROOT / "app/src/main/java/pl/proactivelive/app/InstalledTtsCatalog.java").read_text(encoding="utf-8")
        activity = MAIN.read_text(encoding="utf-8")
        self.assertIn("TextToSpeech.Engine.KEY_FEATURE_NOT_INSTALLED", catalog)
        self.assertIn("voice.isNetworkConnectionRequired()", catalog)
        self.assertIn("EngineEntry", catalog)
        self.assertIn("LanguageEntry", model)
        tts_ui = activity.split("private void showLocalTtsCatalog()", 1)[1].split("private void openSystemTtsSettings()", 1)[0]
        self.assertIn("showLocalTtsEngines", tts_ui)
        self.assertIn("showLocalTtsLanguages", tts_ui)
        self.assertIn("showLocalTtsVoices", tts_ui)


if __name__ == "__main__":
    unittest.main(verbosity=2)
