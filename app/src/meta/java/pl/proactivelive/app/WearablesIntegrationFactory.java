package pl.proactivelive.app;

import android.app.Activity;
import android.content.Context;
import android.content.Intent;

import pl.screenreaders.metawearables.CameraQuality;
import pl.screenreaders.metawearables.MetaCameraPermissionActivity;
import pl.screenreaders.metawearables.MetaWearablesController;

final class WearablesIntegrationFactory {
    private WearablesIntegrationFactory() { }

    static WearablesIntegration create(Context context) {
        return new MetaIntegration(context.getApplicationContext());
    }

    private static final class MetaIntegration implements WearablesIntegration {
        private final MetaWearablesController controller;
        private VoiceInvocationListener voiceInvocationOwner;
        private MetaWearablesController.VoiceInvocationListener controllerVoiceInvocationListener;

        MetaIntegration(Context context) {
            controller = new MetaWearablesController(context);
        }

        @Override public boolean isAvailable() { return true; }
        @Override public boolean initialize() { return controller.initialize(); }
        @Override public boolean startRegistration(Activity activity) {
            return controller.startRegistration(activity);
        }
        @Override public void startUnregistration(Activity activity, java.util.function.Consumer<Boolean> completion) {
            controller.startUnregistration(activity, success -> {
                completion.accept(success);
                return kotlin.Unit.INSTANCE;
            });
        }
        @Override public boolean startRegistrationMonitoring(RegistrationListener listener) {
            return controller.startRegistrationMonitoring(state -> {
                listener.onRegistrationStateChanged(RegistrationState.valueOf(state.name()));
                return kotlin.Unit.INSTANCE;
            });
        }
        @Override public void stopRegistrationMonitoring() { controller.stopRegistrationMonitoring(); }
        @Override public void requestCameraPermission(Activity activity) {
            if (!controller.initialize()) return;
            activity.startActivityForResult(
                    new Intent(activity, MetaCameraPermissionActivity.class),
                    MainActivity.META_CAMERA_PERMISSION);
        }
        @Override public void checkCameraPermissionStatus(java.util.function.Consumer<Boolean> completion) {
            controller.checkCameraPermissionStatus(granted -> {
                completion.accept(granted);
                return kotlin.Unit.INSTANCE;
            });
        }
        @Override public boolean startDeviceMonitoring(AvailabilityListener listener) {
            return controller.startDeviceMonitoring(connected -> {
                listener.onAvailabilityChanged(connected);
                return kotlin.Unit.INSTANCE;
            });
        }
        @Override public void stopDeviceMonitoring() { controller.stopDeviceMonitoring(); }
        @Override public void runConnectionDiagnostic(
                CameraFrameQuality quality, java.util.function.Consumer<DiagnosticResult> completion) {
            CameraQuality metaQuality = switch (quality) {
                case LOW -> CameraQuality.LOW;
                case MEDIUM -> CameraQuality.MEDIUM;
                case HIGH -> CameraQuality.HIGH;
            };
            controller.runConnectionDiagnostic(metaQuality, result ->
                    completion.accept(DiagnosticResult.valueOf(result.name())));
        }
        @Override public boolean isConnectionDiagnosticRunning() {
            return controller.isConnectionDiagnosticRunning();
        }
        @Override public String lastConnectionDiagnosticStageCode() {
            return controller.lastConnectionDiagnosticStageCode();
        }
        @Override public String lastConnectionDiagnosticTrace() {
            return controller.lastConnectionDiagnosticTrace();
        }
        @Override public String lastSessionDiagnosticCode() {
            return controller.lastSessionDiagnosticCode();
        }
        @Override public String lastConnectionDiagnosticStateCode() {
            return controller.lastConnectionDiagnosticStateCode();
        }
        @Override public boolean isVoiceInvocationIntent(Intent intent) {
            return controller.isVoiceInvocationIntent(intent);
        }
        @Override public boolean startVoiceInvocations(VoiceInvocationListener listener) {
            voiceInvocationOwner = listener;
            controllerVoiceInvocationListener = new MetaWearablesController.VoiceInvocationListener() {
                @Override public boolean onLaunchRequested() { return listener.onLaunchRequested(); }
                @Override public void onError() { listener.onError(); }
            };
            return controller.startVoiceInvocations(controllerVoiceInvocationListener);
        }
        @Override public void stopVoiceInvocations(VoiceInvocationListener listener) {
            if (voiceInvocationOwner != listener) return;
            controller.stopVoiceInvocations(controllerVoiceInvocationListener);
            voiceInvocationOwner = null;
            controllerVoiceInvocationListener = null;
        }
        @Override public void startCamera(Listener listener, CameraFrameQuality quality) {
            CameraQuality metaQuality = switch (quality) {
                case LOW -> CameraQuality.LOW;
                case MEDIUM -> CameraQuality.MEDIUM;
                case HIGH -> CameraQuality.HIGH;
            };
            controller.startCamera(new MetaWearablesController.Listener() {
                @Override public void onStateChanged(MetaWearablesController.State state) {
                    if (state == MetaWearablesController.State.STREAMING) listener.onStreamingStarted();
                }
                @Override public void onFrame(byte[] jpeg, int width, int height, long presentationTimeUs) {
                    listener.onFrame(jpeg, width, height, presentationTimeUs);
                }
                @Override public void onCameraPermissionRequired() { listener.onCameraPermissionRequired(); }
                @Override public void onError(String message) { listener.onError(message); }
            }, metaQuality);
        }
        @Override public void stopCamera() { controller.stopCamera(); }
    }
}
