package nz.bindaynz.app.lens

import java.nio.ByteBuffer
import java.nio.ByteOrder
import javax.imageio.ImageIO
import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Test

class LensEncoderTest {
    /** The picture and the embedding Core ML gave for it: the same known answer the iOS app checks at load. */
    @Test fun matchesTheCoreMlEncoder() {
        val image = open("LensReference.png").use(ImageIO::read)
        assertEquals(LensEncoder.SIDE, image.width)
        assertEquals(LensEncoder.SIDE, image.height)
        val pixels = image.getRGB(0, 0, image.width, image.height, null, 0, image.width)
        val expected = open("LensReference.f32").use { it.readBytes() }.let { bytes ->
            FloatArray(bytes.size / 4).also {
                ByteBuffer.wrap(bytes).order(ByteOrder.LITTLE_ENDIAN).asFloatBuffer().get(it)
            }
        }
        LensEncoder(open("lens/encoder.bin")).use { encoder ->
            val cosine = encoder.embed(pixels).zip(expected.asIterable()).sumOf { (a, b) -> (a * b).toDouble() }
            repeat(10) { encoder.embed(pixels) }
            val start = System.nanoTime()
            encoder.embed(pixels)
            println("cosine $cosine, ${(System.nanoTime() - start) / 1_000_000} ms")
            assertTrue("cosine $cosine", cosine >= 0.98)
        }
    }

    private fun open(name: String) = requireNotNull(javaClass.getResourceAsStream("/$name")) { name }
}
