package pl.proactivelive.app;

import android.content.SharedPreferences;

/** Stores aggregate media-test and outgoing-queue metadata, never captured media. */
final class MediaDiagnostics {
    private static final String CAMERA_FRAMES = "diagnostics_camera_frames";
    private static final String CAMERA_BYTES = "diagnostics_camera_bytes";
    private static final String AUDIO_CHUNKS = "diagnostics_audio_chunks";
    private static final String AUDIO_BYTES = "diagnostics_audio_bytes";
    private static final String CAMERA_TEST_RAN = "diagnostics_camera_test_ran";
    private static final String CAMERA_TEST_OK = "diagnostics_camera_test_ok";
    private static final String CAMERA_TEST_BYTES = "diagnostics_camera_test_bytes";
    private static final String AUDIO_TEST_RAN = "diagnostics_audio_test_ran";
    private static final String AUDIO_TEST_OK = "diagnostics_audio_test_ok";
    private static final String AUDIO_TEST_BYTES = "diagnostics_audio_test_bytes";
    private static final String LIVE_CALL_SEEN = "diagnostics_live_call_seen";
    private static SharedPreferences activePreferences;
    private static Snapshot activeSnapshot;
    private static long lastFlushAt;

    record Snapshot(long cameraFrames, long cameraBytes, long audioChunks, long audioBytes,
                    boolean cameraTestRan, boolean cameraTestOk, long cameraTestBytes,
                    boolean audioTestRan, boolean audioTestOk, long audioTestBytes) { }

    private MediaDiagnostics() { }

    static Snapshot empty() {
        return new Snapshot(0, 0, 0, 0, false, false, 0, false, false, 0);
    }

    static Snapshot recordQueued(Snapshot before, String mimeType, int byteCount) {
        if (before == null || mimeType == null || byteCount <= 0) return before == null ? empty() : before;
        if ("image/jpeg".equalsIgnoreCase(mimeType)) {
            return new Snapshot(before.cameraFrames() + 1, before.cameraBytes() + byteCount,
                    before.audioChunks(), before.audioBytes(), before.cameraTestRan(), before.cameraTestOk(),
                    before.cameraTestBytes(), before.audioTestRan(), before.audioTestOk(), before.audioTestBytes());
        }
        if (mimeType.toLowerCase(java.util.Locale.ROOT).startsWith("audio/")) {
            return new Snapshot(before.cameraFrames(), before.cameraBytes(), before.audioChunks() + 1,
                    before.audioBytes() + byteCount, before.cameraTestRan(), before.cameraTestOk(),
                    before.cameraTestBytes(), before.audioTestRan(), before.audioTestOk(), before.audioTestBytes());
        }
        return before;
    }

    static Snapshot recordLocalTest(Snapshot before, boolean camera, boolean success, long byteCount) {
        Snapshot current = before == null ? empty() : before;
        long safeBytes = Math.max(0, byteCount);
        return camera
                ? new Snapshot(current.cameraFrames(), current.cameraBytes(), current.audioChunks(), current.audioBytes(),
                        true, success, safeBytes, current.audioTestRan(), current.audioTestOk(), current.audioTestBytes())
                : new Snapshot(current.cameraFrames(), current.cameraBytes(), current.audioChunks(), current.audioBytes(),
                        current.cameraTestRan(), current.cameraTestOk(), current.cameraTestBytes(), true, success, safeBytes);
    }

    static Snapshot snapshot(SharedPreferences preferences) {
        if (preferences == null) return empty();
        synchronized (MediaDiagnostics.class) {
            if (preferences == activePreferences && activeSnapshot != null) {
                flush(preferences);
                return activeSnapshot;
            }
            return read(preferences);
        }
    }

    static boolean hasLiveCall(SharedPreferences preferences) {
        return preferences != null && preferences.getBoolean(LIVE_CALL_SEEN, false);
    }

    static void beginLiveCall(SharedPreferences preferences) {
        synchronized (MediaDiagnostics.class) {
            Snapshot old = read(preferences);
            activePreferences = preferences;
            activeSnapshot = new Snapshot(0, 0, 0, 0, old.cameraTestRan(), old.cameraTestOk(), old.cameraTestBytes(),
                    old.audioTestRan(), old.audioTestOk(), old.audioTestBytes());
            lastFlushAt = 0;
            preferences.edit().putBoolean(LIVE_CALL_SEEN, true).apply();
            flush(preferences);
        }
    }

    static void recordQueued(SharedPreferences preferences, String mimeType, int byteCount) {
        if (preferences == null || byteCount <= 0) return;
        synchronized (MediaDiagnostics.class) {
            if (preferences != activePreferences || activeSnapshot == null) {
                activePreferences = preferences;
                activeSnapshot = read(preferences);
            }
            activeSnapshot = recordQueued(activeSnapshot, mimeType, byteCount);
            long now = System.currentTimeMillis();
            if (now - lastFlushAt >= 1_000) flush(preferences);
        }
    }

    static void recordLocalTest(SharedPreferences preferences, boolean camera, boolean success, long byteCount) {
        if (preferences == null) return;
        synchronized (MediaDiagnostics.class) {
            Snapshot current = preferences == activePreferences && activeSnapshot != null
                    ? activeSnapshot : read(preferences);
            Snapshot updated = recordLocalTest(current, camera, success, byteCount);
            if (preferences == activePreferences) activeSnapshot = updated;
            write(preferences, updated);
            lastFlushAt = System.currentTimeMillis();
        }
    }

    static void flush(SharedPreferences preferences) {
        if (preferences == null) return;
        synchronized (MediaDiagnostics.class) {
            if (preferences == activePreferences && activeSnapshot != null) {
                write(preferences, activeSnapshot);
                lastFlushAt = System.currentTimeMillis();
            }
        }
    }

    static Snapshot read(SharedPreferences preferences) {
        if (preferences == null) return empty();
        return new Snapshot(preferences.getLong(CAMERA_FRAMES, 0), preferences.getLong(CAMERA_BYTES, 0),
                preferences.getLong(AUDIO_CHUNKS, 0), preferences.getLong(AUDIO_BYTES, 0),
                preferences.getBoolean(CAMERA_TEST_RAN, false), preferences.getBoolean(CAMERA_TEST_OK, false),
                preferences.getLong(CAMERA_TEST_BYTES, 0), preferences.getBoolean(AUDIO_TEST_RAN, false),
                preferences.getBoolean(AUDIO_TEST_OK, false), preferences.getLong(AUDIO_TEST_BYTES, 0));
    }

    private static void write(SharedPreferences preferences, Snapshot value) {
        preferences.edit().putLong(CAMERA_FRAMES, value.cameraFrames()).putLong(CAMERA_BYTES, value.cameraBytes())
                .putLong(AUDIO_CHUNKS, value.audioChunks()).putLong(AUDIO_BYTES, value.audioBytes())
                .putBoolean(CAMERA_TEST_RAN, value.cameraTestRan()).putBoolean(CAMERA_TEST_OK, value.cameraTestOk())
                .putLong(CAMERA_TEST_BYTES, value.cameraTestBytes()).putBoolean(AUDIO_TEST_RAN, value.audioTestRan())
                .putBoolean(AUDIO_TEST_OK, value.audioTestOk()).putLong(AUDIO_TEST_BYTES, value.audioTestBytes())
                .apply();
    }
}
