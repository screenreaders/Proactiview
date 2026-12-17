package pl.proactivelive.app;

import static org.junit.Assert.assertEquals;
import static org.junit.Assert.assertFalse;
import static org.junit.Assert.assertTrue;

import org.junit.Test;

public final class CameraFrameQualityTest {
    @Test
    public void recordingPreferenceDefaultsEnabledAndControlsHistoryNavigation() {
        assertTrue(HistoryRecordingPolicy.enabledByDefault());
        assertTrue(HistoryRecordingPolicy.showNavigation(true));
        assertFalse(HistoryRecordingPolicy.showNavigation(false));
        assertTrue(HistoryRecordingPolicy.persistConversation(true));
        assertFalse(HistoryRecordingPolicy.persistConversation(false));
        assertTrue(HistoryRecordingPolicy.shouldRecord(true));
        assertFalse(HistoryRecordingPolicy.shouldRecord(false));
        assertTrue(HistoryRecordingPolicy.acceptTranscript(true));
        assertFalse(HistoryRecordingPolicy.acceptTranscript(false));
        assertFalse(HistoryRecordingPolicy.discardPendingChanges(true));
        assertTrue(HistoryRecordingPolicy.discardPendingChanges(false));
        assertFalse(HistoryRecordingPolicy.canPersistQueuedChanges(true, 4L, 5L));
        assertTrue(HistoryRecordingPolicy.canPersistQueuedChanges(true, 5L, 5L));
        assertFalse(HistoryRecordingPolicy.canPersistQueuedChanges(false, 5L, 5L));
    }

    @Test
    public void phoneAndMetaQualityPreferencesAreIndependentAndLegacyValueMigratesToBoth() {
        assertEquals(CameraFrameQuality.MEDIUM,
                CameraQualityPreferences.phone("medium", "high", "low"));
        assertEquals(CameraFrameQuality.HIGH,
                CameraQualityPreferences.meta("medium", "high", "low"));
        assertEquals(CameraFrameQuality.LOW,
                CameraQualityPreferences.phone("low", "high", "medium"));
        assertEquals(CameraFrameQuality.MEDIUM,
                CameraQualityPreferences.meta("low", null, "medium"));
        assertEquals(CameraFrameQuality.MEDIUM,
                CameraQualityPreferences.phone(null, null, "medium"));
        assertEquals(CameraFrameQuality.MEDIUM,
                CameraQualityPreferences.meta(null, null, "medium"));
        assertEquals(CameraFrameQuality.HIGH, CameraQualityPreferences.phone(null, null, null));
        assertEquals(CameraFrameQuality.HIGH, CameraQualityPreferences.meta(null, null, null));
    }

    @Test
    public void missingOrUnknownPreferenceDefaultsToHighestQuality() {
        assertEquals(CameraFrameQuality.HIGH, CameraFrameQuality.fromPreference(null));
        assertEquals(CameraFrameQuality.HIGH, CameraFrameQuality.fromPreference("unknown"));
    }

    @Test
    public void everyQualityLevelHasStablePreferenceAndDeviceReferenceDimensions() {
        assertEquals("low", CameraFrameQuality.LOW.preferenceValue());
        assertEquals(360, CameraFrameQuality.LOW.metaWidth());
        assertEquals(640, CameraFrameQuality.LOW.metaHeight());
        assertEquals(360, CameraFrameQuality.LOW.phoneReferenceWidth());
        assertEquals(640, CameraFrameQuality.LOW.phoneReferenceHeight());

        assertEquals("medium", CameraFrameQuality.MEDIUM.preferenceValue());
        assertEquals(504, CameraFrameQuality.MEDIUM.metaWidth());
        assertEquals(896, CameraFrameQuality.MEDIUM.metaHeight());
        assertEquals(960, CameraFrameQuality.MEDIUM.phoneReferenceWidth());
        assertEquals(540, CameraFrameQuality.MEDIUM.phoneReferenceHeight());

        assertEquals("high", CameraFrameQuality.HIGH.preferenceValue());
        assertEquals(720, CameraFrameQuality.HIGH.metaWidth());
        assertEquals(1280, CameraFrameQuality.HIGH.metaHeight());
        assertEquals(1920, CameraFrameQuality.HIGH.phoneReferenceWidth());
        assertEquals(1080, CameraFrameQuality.HIGH.phoneReferenceHeight());
    }

    @Test
    public void preferenceValueRoundTripsToItsQuality() {
        for (CameraFrameQuality quality : CameraFrameQuality.values()) {
            assertEquals(quality, CameraFrameQuality.fromPreference(quality.preferenceValue()));
        }
    }

    @Test
    public void cameraOutputSizeSelectionChoosesAreaClosestToQualityTarget() {
        assertEquals(2, CameraFrameQuality.HIGH.closestOutputAreaIndex(new long[]{307_200, 921_600, 2_073_600}));
        assertEquals(1, CameraFrameQuality.MEDIUM.closestOutputAreaIndex(new long[]{307_200, 518_400, 2_073_600}));
        assertEquals(0, CameraFrameQuality.LOW.closestOutputAreaIndex(new long[]{230_400, 460_800}));
    }

    @Test
    public void emptyCameraSizeListHasNoSelection() {
        assertEquals(-1, CameraFrameQuality.HIGH.closestOutputAreaIndex(new long[0]));
    }
}
