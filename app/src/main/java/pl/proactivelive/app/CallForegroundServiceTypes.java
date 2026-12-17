package pl.proactivelive.app;

import android.content.pm.ServiceInfo;

final class CallForegroundServiceTypes {
    private CallForegroundServiceTypes() { }

    static boolean shouldUseMetaConnectedDevice(int apiLevel, boolean available,
                                                boolean bluetoothConnectGranted,
                                                boolean selected) {
        return available && selected && (apiLevel < 31 || bluetoothConnectGranted);
    }

    // CallService uses the typed startForeground overload only on API 29+.
    @android.annotation.SuppressLint("InlinedApi")
    static int forApi(int apiLevel, boolean microphone, boolean camera,
                      boolean projecting, boolean connectedDevice) {
        if (apiLevel < 29) return 0;
        int types = ServiceInfo.FOREGROUND_SERVICE_TYPE_MEDIA_PLAYBACK;
        if (projecting) types |= ServiceInfo.FOREGROUND_SERVICE_TYPE_MEDIA_PROJECTION;
        if (apiLevel >= 30) {
            if (microphone) types |= ServiceInfo.FOREGROUND_SERVICE_TYPE_MICROPHONE;
            if (camera) types |= ServiceInfo.FOREGROUND_SERVICE_TYPE_CAMERA;
        }
        if (connectedDevice) {
            types |= ServiceInfo.FOREGROUND_SERVICE_TYPE_CONNECTED_DEVICE;
        }
        return types;
    }
}
