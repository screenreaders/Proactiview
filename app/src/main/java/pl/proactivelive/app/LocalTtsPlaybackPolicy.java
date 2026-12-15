package pl.proactivelive.app;

final class LocalTtsPlaybackPolicy {
    private LocalTtsPlaybackPolicy() { }

    static boolean shouldSpeakTranscript(boolean fromGemini, boolean localTtsEnabled) {
        return shouldSpeakTranscript(fromGemini, localTtsEnabled, false);
    }

    static boolean shouldSpeakTranscript(boolean fromGemini, boolean localTtsEnabled, boolean suppressed) {
        return fromGemini && localTtsEnabled && !suppressed;
    }

    static boolean shouldPlayGeminiAudio(boolean localTtsEnabled) {
        return !localTtsEnabled;
    }
}
