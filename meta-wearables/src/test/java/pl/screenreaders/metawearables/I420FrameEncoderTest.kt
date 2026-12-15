package pl.screenreaders.metawearables

import org.junit.Assert.assertArrayEquals
import org.junit.Test

class I420FrameEncoderTest {
    @Test
    fun convertsPlanarI420ChromaToInterleavedNV21() {
        val input = byteArrayOf(
            16, 16, 16, 16, // Y
            10, // U
            20, // V
        )

        val result = I420FrameEncoder.toNv21(input, width = 2, height = 2)

        assertArrayEquals(byteArrayOf(16, 16, 16, 16, 20, 10), result)
    }

    @Test(expected = IllegalArgumentException::class)
    fun rejectsBuffersWithUnexpectedLength() {
        I420FrameEncoder.toNv21(byteArrayOf(1, 2, 3), width = 2, height = 2)
    }
}
