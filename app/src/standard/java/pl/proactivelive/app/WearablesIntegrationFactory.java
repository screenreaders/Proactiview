package pl.proactivelive.app;

import android.content.Context;

final class WearablesIntegrationFactory {
    private WearablesIntegrationFactory() { }

    static WearablesIntegration create(Context context) {
        return new WearablesIntegration() {
            @Override public boolean isAvailable() { return false; }
            @Override public boolean initialize() { return false; }
            @Override public boolean startRegistration(android.app.Activity activity) { return false; }
            @Override public void startUnregistration(android.app.Activity activity, java.util.function.Consumer<Boolean> completion) {
                completion.accept(false);
            }
            @Override public boolean startRegistrationMonitoring(RegistrationListener listener) {
                listener.onRegistrationStateChanged(RegistrationState.UNKNOWN);
                return false;
            }
            @Override public void stopRegistrationMonitoring() { }
            @Override public void requestCameraPermission(android.app.Activity activity) { }
            @Override public void checkCameraPermissionStatus(java.util.function.Consumer<Boolean> completion) {
                completion.accept(null);
            }
            @Override public boolean startDeviceMonitoring(AvailabilityListener listener) { return false; }
            @Override public void stopDeviceMonitoring() { }
            @Override public void runConnectionDiagnostic(CameraFrameQuality quality, java.util.function.Consumer<DiagnosticResult> completion) {
                completion.accept(DiagnosticResult.UNAVAILABLE);
            }
            @Override public boolean isConnectionDiagnosticRunning() { return false; }
            @Override public String lastConnectionDiagnosticStageCode() { return "not_applicable"; }
            @Override public String lastConnectionDiagnosticTrace() { return "not_applicable"; }
            @Override public void startCamera(Listener listener, CameraFrameQuality quality) { }
            @Override public void stopCamera() { }
            @Override public boolean isVoiceInvocationIntent(android.content.Intent intent) { return false; }
            @Override public boolean startVoiceInvocations(VoiceInvocationListener listener) { return false; }
            @Override public void stopVoiceInvocations(VoiceInvocationListener listener) { }
        };
    }
}
