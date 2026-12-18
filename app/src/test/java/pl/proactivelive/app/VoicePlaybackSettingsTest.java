package pl.proactivelive.app;

import static org.junit.Assert.assertEquals;

import org.junit.Test;

public final class VoicePlaybackSettingsTest {
    @Test
    public void keepsPlaybackSettingsInsideApplicationOwnedRanges() {
        VoicePlaybackSettings defaults = VoicePlaybackSettings.fromPercent(100, 100);
        assertEquals(1.0f, defaults.speedRatio(), 0.0001f);
        assertEquals(1.0f, defaults.volumeRatio(), 0.0001f);

        VoicePlaybackSettings minimum = VoicePlaybackSettings.fromPercent(-20, -1);
        assertEquals(0.5f, minimum.speedRatio(), 0.0001f);
        assertEquals(0.0f, minimum.volumeRatio(), 0.0001f);

        VoicePlaybackSettings maximum = VoicePlaybackSettings.fromPercent(300, 150);
        assertEquals(2.0f, maximum.speedRatio(), 0.0001f);
        assertEquals(1.0f, maximum.volumeRatio(), 0.0001f);
        assertEquals(200, VoicePlaybackSettings.clampSpeedPercent(999));
        assertEquals(50, VoicePlaybackSettings.clampSpeedPercent(-1));
        assertEquals(100, VoicePlaybackSettings.clampVolumePercent(999));
        assertEquals(0, VoicePlaybackSettings.clampVolumePercent(-1));
    }
}
