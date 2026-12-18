package pl.proactivelive.app;

/** Stable, exact Android TTS choice selected from the installed engine catalog. */
record LocalTtsVoiceSelection(String enginePackageName, String languageTag, String voiceName) { }
