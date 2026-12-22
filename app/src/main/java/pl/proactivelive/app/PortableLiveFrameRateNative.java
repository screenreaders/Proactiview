package pl.proactivelive.app;

final class PortableLiveFrameRateNative {
    static {
        System.loadLibrary("vena_archive");
    }

    private PortableLiveFrameRateNative() {}

    static int maximumFramesPerSecond() {
        return nativeMaximumFramesPerSecond();
    }

    static boolean canPublish(long lastFrameUptimeNanos, long nowUptimeNanos) {
        return nativeCanPublish(lastFrameUptimeNanos, nowUptimeNanos);
    }

    private static native int nativeMaximumFramesPerSecond();

    private static native boolean nativeCanPublish(long lastFrameUptimeNanos, long nowUptimeNanos);
}
