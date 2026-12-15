package pl.screenreaders.metawearables

import com.meta.wearable.dat.camera.types.VideoQuality
import org.junit.Assert.assertEquals
import org.junit.Test

class CameraQualityTest {
    @Test
    fun mapsAllTiersToTheMatchingMetaDatPreset() {
        assertEquals(VideoQuality.LOW, CameraQuality.LOW.toDatQuality())
        assertEquals(VideoQuality.MEDIUM, CameraQuality.MEDIUM.toDatQuality())
        assertEquals(VideoQuality.HIGH, CameraQuality.HIGH.toDatQuality())
    }

    @Test
    fun keepsMediumAsTheLegacyDefaultForExistingConsumers() {
        assertEquals(CameraQuality.MEDIUM, CameraQuality.DEFAULT)
    }
}
