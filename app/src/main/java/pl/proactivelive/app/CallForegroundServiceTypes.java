package pl.proactivelive.app;

import android.content.pm.ServiceInfo;

final class CallForegroundServiceTypes {
    private CallForegroundServiceTypes() { }

    static boolean shouldUseMetaConnectedDevice(int apiLevel, boolean available,
                                                boolean bluetoothConnectGranted,
                                                boolean selected) {
        return available && selected && (apiLevel < 31 || bluetoothConnectGranted);
    }

    static int forApi(int apiLevel, boolean microphone, boolean camera,
                      boolean projecting, boolean connectedDevice) {
        int types = ServiceInfo.FOREGROUND_SERVICE_TYPE_MEDIA_PLAYBACK;
        if (projecting) types |= ServiceInfo.FOREGROUND_SERVICE_TYPE_MEDIA_PROJECTION;
        if (apiLevel >= 30) {
            if (microphone) types |= ServiceInfo.FOREGROUND_SERVICE_TYPE_MICROPHONE;
            if (camera) types |= ServiceInfo.FOREGROUND_SERVICE_TYPE_CAMERA;
        }
        if (apiLevel >= 29 && connectedDevice) {
            types |= ServiceInfo.FOREGROUND_SERVICE_TYPE_CONNECTED_DEVICE;
        }
        return types;
    }
}
