package pl.proactivelive.app;

/** Resolves independent quality values while preserving the original shared preference. */
final class CameraQualityPreferences {
    private CameraQualityPreferences() { }

    static CameraFrameQuality phone(String phoneValue, String metaValue, String legacyValue) {
        if (phoneValue != null) return CameraFrameQuality.fromPreference(phoneValue);
        if (legacyValue != null) return CameraFrameQuality.fromPreference(legacyValue);
        return CameraFrameQuality.fromPreference(null);
    }

    static CameraFrameQuality meta(String phoneValue, String metaValue, String legacyValue) {
        if (metaValue != null) return CameraFrameQuality.fromPreference(metaValue);
        if (legacyValue != null) return CameraFrameQuality.fromPreference(legacyValue);
        return CameraFrameQuality.fromPreference(null);
    }
}
