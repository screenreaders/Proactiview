package pl.proactivelive.app;

import static org.junit.Assert.assertEquals;
import static org.junit.Assert.assertFalse;
import static org.junit.Assert.assertTrue;

import android.content.pm.ServiceInfo;
import org.junit.Test;

public final class CallForegroundServiceTypesTest {
    @Test
    public void metaCameraAddsConnectedDeviceButNotPhoneCameraType() {
        int types = CallForegroundServiceTypes.forApi(34, true, false, false, true);

        assertTrue((types & ServiceInfo.FOREGROUND_SERVICE_TYPE_MEDIA_PLAYBACK) != 0);
        assertTrue((types & ServiceInfo.FOREGROUND_SERVICE_TYPE_MICROPHONE) != 0);
        assertTrue((types & ServiceInfo.FOREGROUND_SERVICE_TYPE_CONNECTED_DEVICE) != 0);
        assertFalse((types & ServiceInfo.FOREGROUND_SERVICE_TYPE_CAMERA) != 0);
    }

    @Test
    public void phoneCameraDoesNotAddConnectedDeviceType() {
        int types = CallForegroundServiceTypes.forApi(34, true, true, false, false);

        assertTrue((types & ServiceInfo.FOREGROUND_SERVICE_TYPE_CAMERA) != 0);
        assertFalse((types & ServiceInfo.FOREGROUND_SERVICE_TYPE_CONNECTED_DEVICE) != 0);
    }

    @Test
    public void legacyApiDoesNotReceiveForegroundServiceTypes() {
        assertEquals(0, CallForegroundServiceTypes.forApi(28, true, true, true, true));
    }

    @Test
    public void api29ReceivesOnlyTypesAvailableOnApi29() {
        int types = CallForegroundServiceTypes.forApi(29, true, true, true, true);

        assertTrue((types & ServiceInfo.FOREGROUND_SERVICE_TYPE_MEDIA_PLAYBACK) != 0);
        assertTrue((types & ServiceInfo.FOREGROUND_SERVICE_TYPE_MEDIA_PROJECTION) != 0);
        assertTrue((types & ServiceInfo.FOREGROUND_SERVICE_TYPE_CONNECTED_DEVICE) != 0);
        assertFalse((types & ServiceInfo.FOREGROUND_SERVICE_TYPE_MICROPHONE) != 0);
        assertFalse((types & ServiceInfo.FOREGROUND_SERVICE_TYPE_CAMERA) != 0);
    }

    @Test
    public void metaSourceDoesNotRequireBluetoothConnectBeforeApi31() {
        assertTrue(CallForegroundServiceTypes.shouldUseMetaConnectedDevice(
                30, true, false, true));
    }

    @Test
    public void metaSourceRequiresBluetoothConnectOnApi31AndNewer() {
        assertFalse(CallForegroundServiceTypes.shouldUseMetaConnectedDevice(
                31, true, false, true));
        assertTrue(CallForegroundServiceTypes.shouldUseMetaConnectedDevice(
                31, true, true, true));
    }

    @Test
    public void standardBuildOrUnselectedSourceDoesNotUseConnectedDevice() {
        assertFalse(CallForegroundServiceTypes.shouldUseMetaConnectedDevice(
                34, false, true, true));
        assertFalse(CallForegroundServiceTypes.shouldUseMetaConnectedDevice(
                34, true, true, false));
    }
}
