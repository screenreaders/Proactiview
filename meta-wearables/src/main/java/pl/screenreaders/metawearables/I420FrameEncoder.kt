package pl.screenreaders.metawearables

/** Converts a tightly packed I420 video frame to Android's NV21 layout. */
object I420FrameEncoder {
    @JvmStatic
    fun toNv21(i420: ByteArray, width: Int, height: Int): ByteArray {
        require(width > 0 && height > 0 && width % 2 == 0 && height % 2 == 0) {
            "I420 frames need positive, even dimensions"
        }
        val ySizeLong = width.toLong() * height.toLong()
        require(ySizeLong <= Int.MAX_VALUE && ySizeLong + ySizeLong / 2 <= Int.MAX_VALUE) {
            "I420 frame dimensions exceed supported buffer size"
        }
        val ySize = ySizeLong.toInt()
        val chromaSize = ySize / 4
        val requiredSize = ySize + chromaSize * 2
        require(i420.size >= requiredSize) { "I420 frame buffer is shorter than its dimensions" }

        val nv21 = ByteArray(requiredSize)
        System.arraycopy(i420, 0, nv21, 0, ySize)
        val uOffset = ySize
        val vOffset = ySize + chromaSize
        var output = ySize
        for (index in 0 until chromaSize) {
            nv21[output++] = i420[vOffset + index]
            nv21[output++] = i420[uOffset + index]
        }
        return nv21
    }
}
