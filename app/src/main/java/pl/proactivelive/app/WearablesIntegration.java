package pl.proactivelive.app;

import android.app.Activity;
import android.content.Intent;

import java.util.function.Consumer;

/** App-facing boundary; the DAT implementation lives in the optional Meta build variant. */
public interface WearablesIntegration {
    enum RegistrationState { UNKNOWN, UNREGISTERED, REGISTERING, REGISTERED, UNREGISTERING }
    enum DiagnosticResult {
        UNAVAILABLE,
        CONNECTION_UNKNOWN,
        APP_NOT_REGISTERED,
        GLASSES_NOT_CONNECTED,
        CAMERA_PERMISSION_REQUIRED,
        CAMERA_STREAM_OK,
        CAMERA_STREAM_FAILED,
        CAMERA_STREAM_TIMEOUT,
        CAMERA_STOP_FAILED,
        CAMERA_BUSY
    }

    String AUTO_CAMERA_SOURCE_PREFERENCE = "automatic_camera_source";
    String META_CAMERA_PERMISSION_PREFERENCE = "meta_camera_permission_granted";

    interface AvailabilityListener {
        void onAvailabilityChanged(boolean connected);
    }

    interface RegistrationListener {
        void onRegistrationStateChanged(RegistrationState state);
    }

    interface Listener {
        void onStreamingStarted();
        void onFrame(byte[] jpeg, int width, int height, long presentationTimeUs);
        void onCameraPermissionRequired();
        void onError(String message);
    }

    interface VoiceInvocationListener {
        boolean onLaunchRequested();
        void onError();
    }

    boolean isAvailable();
    boolean initialize();
    boolean startRegistration(Activity activity);
    void startUnregistration(Activity activity, Consumer<Boolean> completion);
    boolean startRegistrationMonitoring(RegistrationListener listener);
    void stopRegistrationMonitoring();
    void requestCameraPermission(Activity activity);
    void checkCameraPermissionStatus(Consumer<Boolean> completion);
    boolean startDeviceMonitoring(AvailabilityListener listener);
    void stopDeviceMonitoring();
    void runConnectionDiagnostic(CameraFrameQuality quality, Consumer<DiagnosticResult> completion);
    boolean isConnectionDiagnosticRunning();
    String lastConnectionDiagnosticStageCode();
    String lastConnectionDiagnosticTrace();
    String lastSessionDiagnosticCode();
    String lastConnectionDiagnosticStateCode();
    void startCamera(Listener listener, CameraFrameQuality quality);
    void stopCamera();
    boolean isVoiceInvocationIntent(Intent intent);
    boolean startVoiceInvocations(VoiceInvocationListener listener);
    void stopVoiceInvocations(VoiceInvocationListener listener);
}
