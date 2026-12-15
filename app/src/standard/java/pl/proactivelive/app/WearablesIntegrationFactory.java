package pl.proactivelive.app;

import android.content.Context;

final class WearablesIntegrationFactory {
    private WearablesIntegrationFactory() { }

    static WearablesIntegration create(Context context) {
        return new WearablesIntegration() {
            @Override public boolean isAvailable() { return false; }
            @Override public boolean initialize() { return false; }
            @Override public boolean startRegistration(android.app.Activity activity) { return false; }
            @Override public void requestCameraPermission(android.app.Activity activity) { }
            @Override public boolean startDeviceMonitoring(AvailabilityListener listener) { return false; }
            @Override public void stopDeviceMonitoring() { }
            @Override public void startCamera(Listener listener, CameraFrameQuality quality) { }
            @Override public void stopCamera() { }
        };
    }
}
