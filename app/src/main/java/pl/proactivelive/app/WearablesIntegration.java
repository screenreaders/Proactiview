package pl.proactivelive.app;

import android.app.Activity;

/** App-facing boundary; the DAT implementation lives in the optional Meta build variant. */
public interface WearablesIntegration {
    String AUTO_CAMERA_SOURCE_PREFERENCE = "automatic_camera_source";
    String META_CAMERA_PERMISSION_PREFERENCE = "meta_camera_permission_granted";

    interface AvailabilityListener {
        void onAvailabilityChanged(boolean connected);
    }

    interface Listener {
        void onStreamingStarted();
        void onFrame(byte[] jpeg, int width, int height, long presentationTimeUs);
        void onCameraPermissionRequired();
        void onError(String message);
    }

    boolean isAvailable();
    boolean initialize();
    boolean startRegistration(Activity activity);
    void requestCameraPermission(Activity activity);
    boolean startDeviceMonitoring(AvailabilityListener listener);
    void stopDeviceMonitoring();
    void startCamera(Listener listener, CameraFrameQuality quality);
    void stopCamera();
}
