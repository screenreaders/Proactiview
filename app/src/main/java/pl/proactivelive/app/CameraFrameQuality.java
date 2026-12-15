package pl.proactivelive.app;

import java.util.Locale;

/** Quality tier used when selecting the camera frame sent to Gemini. */
public enum CameraFrameQuality {
    LOW("low", 360, 640, 360, 640),
    MEDIUM("medium", 504, 896, 960, 540),
    HIGH("high", 720, 1280, 1920, 1080);

    public static final CameraFrameQuality DEFAULT = HIGH;

    private final String preferenceValue;
    private final int metaWidth;
    private final int metaHeight;
    private final int phoneReferenceWidth;
    private final int phoneReferenceHeight;

    CameraFrameQuality(String preferenceValue, int metaWidth, int metaHeight,
                       int phoneReferenceWidth, int phoneReferenceHeight) {
        this.preferenceValue = preferenceValue;
        this.metaWidth = metaWidth;
        this.metaHeight = metaHeight;
        this.phoneReferenceWidth = phoneReferenceWidth;
        this.phoneReferenceHeight = phoneReferenceHeight;
    }

    public static CameraFrameQuality fromPreference(String value) {
        if (value == null) return DEFAULT;
        String normalized = value.toLowerCase(Locale.ROOT);
        for (CameraFrameQuality quality : values()) {
            if (quality.preferenceValue.equals(normalized)) return quality;
        }
        return DEFAULT;
    }

    public String preferenceValue() { return preferenceValue; }
    public int metaWidth() { return metaWidth; }
    public int metaHeight() { return metaHeight; }
    public int phoneReferenceWidth() { return phoneReferenceWidth; }
    public int phoneReferenceHeight() { return phoneReferenceHeight; }

    public int closestOutputAreaIndex(long[] areas) {
        if (areas == null || areas.length == 0) return -1;
        long target = (long) phoneReferenceWidth * phoneReferenceHeight;
        int bestIndex = -1;
        long bestDistance = Long.MAX_VALUE;
        for (int i = 0; i < areas.length; i++) {
            if (areas[i] <= 0) continue;
            long distance = Math.abs(areas[i] - target);
            if (distance < bestDistance) {
                bestDistance = distance;
                bestIndex = i;
            }
        }
        return bestIndex;
    }
}
