package pl.proactivelive.app;

import static org.junit.Assert.assertFalse;
import static org.junit.Assert.assertTrue;

import org.junit.Test;

public final class LocalTtsPlaybackPolicyTest {
    @Test
    public void localModeUsesTranscriptAndSuppressesGeminiAudioPlayback() {
        assertTrue(LocalTtsPlaybackPolicy.shouldSpeakTranscript(true, true));
        assertFalse(LocalTtsPlaybackPolicy.shouldSpeakTranscript(false, true));
        assertFalse(LocalTtsPlaybackPolicy.shouldPlayGeminiAudio(true));
    }

    @Test
    public void doesNotReadOutputFromAnInterruptedOrSuppressedTurn() {
        assertFalse(LocalTtsPlaybackPolicy.shouldSpeakTranscript(true, true, true));
        assertFalse(LocalTtsPlaybackPolicy.shouldSpeakTranscript(true, false, false));
        assertFalse(LocalTtsPlaybackPolicy.shouldSpeakTranscript(false, true, false));
    }

    @Test
    public void GeminiAudioRemainsTheDefaultPlaybackWhenLocalModeIsDisabled() {
        assertFalse(LocalTtsPlaybackPolicy.shouldSpeakTranscript(true, false));
        assertTrue(LocalTtsPlaybackPolicy.shouldPlayGeminiAudio(false));
    }
}
