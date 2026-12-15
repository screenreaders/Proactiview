package pl.proactivelive.app;

import static org.junit.Assert.assertEquals;

import org.junit.Test;

public final class CameraSourcePolicyTest {
    @Test
    public void connectedGlassesArePreferredWhenAutomaticSelectionIsEnabled() {
        assertEquals(CameraSourcePolicy.Source.META,
                CameraSourcePolicy.preferredSource(true, true, true));
    }

    @Test
    public void disconnectedGlassesFallBackToPhoneCamera() {
        assertEquals(CameraSourcePolicy.Source.PHONE,
                CameraSourcePolicy.preferredSource(true, true, false));
    }

    @Test
    public void waitsUntilConnectionStateIsKnownBeforeSelectingSource() {
        assertEquals(CameraSourcePolicy.Source.WAITING,
                CameraSourcePolicy.preferredSource(true, false, false));
    }

    @Test
    public void disabledAutomaticSelectionKeepsPhoneCamera() {
        assertEquals(CameraSourcePolicy.Source.PHONE,
                CameraSourcePolicy.preferredSource(false, true, true));
    }
}
