package pl.proactivelive.app;

/** App-local speech playback parameters; never changes the device volume. */
record VoicePlaybackSettings(float speedRatio, float volumeRatio) {
    static final int MIN_SPEED_PERCENT = 50;
    static final int MAX_SPEED_PERCENT = 200;
    static final int DEFAULT_SPEED_PERCENT = 100;
    static final int MIN_VOLUME_PERCENT = 0;
    static final int MAX_VOLUME_PERCENT = 100;
    static final int DEFAULT_VOLUME_PERCENT = 100;

    static int clampSpeedPercent(int speedPercent) {
        return Math.max(MIN_SPEED_PERCENT, Math.min(MAX_SPEED_PERCENT, speedPercent));
    }

    static int clampVolumePercent(int volumePercent) {
        return Math.max(MIN_VOLUME_PERCENT, Math.min(MAX_VOLUME_PERCENT, volumePercent));
    }

    static VoicePlaybackSettings fromPercent(int speedPercent, int volumePercent) {
        int speed = clampSpeedPercent(speedPercent);
        int volume = clampVolumePercent(volumePercent);
        return new VoicePlaybackSettings(speed / 100.0f, volume / 100.0f);
    }
}
