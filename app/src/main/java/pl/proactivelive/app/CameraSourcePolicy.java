package pl.proactivelive.app;

/** Selects a camera source from the current wearable connection state. */
public final class CameraSourcePolicy {
    public enum Source {
        WAITING,
        PHONE,
        META
    }

    private CameraSourcePolicy() {}

    public static Source preferredSource(
            boolean automaticSelectionEnabled,
            boolean connectionStateKnown,
            boolean glassesConnected) {
        if (!automaticSelectionEnabled) return Source.PHONE;
        if (!connectionStateKnown) return Source.WAITING;
        return glassesConnected ? Source.META : Source.PHONE;
    }
}
