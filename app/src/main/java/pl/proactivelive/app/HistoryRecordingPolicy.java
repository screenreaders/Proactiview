package pl.proactivelive.app;

/** Policy for retaining conversation history. */
final class HistoryRecordingPolicy {
    private HistoryRecordingPolicy() {}

    public static boolean enabledByDefault() { return true; }
    public static boolean persistConversation(boolean enabled) { return enabled; }
    public static boolean showNavigation(boolean enabled) { return enabled; }
    public static boolean acceptTranscript(boolean enabled) { return enabled; }
    public static boolean discardPendingChanges(boolean enabled) { return !enabled; }
    static boolean shouldRecord(boolean enabled) { return enabled; }
    static boolean canPersistQueuedChanges(boolean enabled, long scheduledGeneration, long currentGeneration) {
        return enabled && scheduledGeneration == currentGeneration;
    }
}
