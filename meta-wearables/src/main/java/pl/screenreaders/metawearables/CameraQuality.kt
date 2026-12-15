package pl.screenreaders.metawearables

import com.meta.wearable.dat.camera.types.VideoQuality

/** Host-independent quality tiers for the reusable Meta camera adapter. */
enum class CameraQuality {
    LOW,
    MEDIUM,
    HIGH;

    internal fun toDatQuality(): VideoQuality = when (this) {
        LOW -> VideoQuality.LOW
        MEDIUM -> VideoQuality.MEDIUM
        HIGH -> VideoQuality.HIGH
    }

    companion object {
        val DEFAULT = MEDIUM
    }
}
