package nz.bindaynz.app.lens

import java.io.InputStream
import java.nio.ByteBuffer
import java.nio.ByteOrder
import kotlin.math.exp
import kotlinx.serialization.Serializable
import kotlinx.serialization.json.Json
import nz.bindaynz.app.core.Catalog
import nz.bindaynz.app.core.LensItem

data class LensGuess(val item: LensItem, val confidence: Double)

/**
 * Names the thing in a picture: the encoder's embedding against one text embedding per catalogue thing, as on iOS.
 * Everything runs on the phone. Call [read] from one thread at a time.
 */
class LensRecognizer(val catalog: Catalog, private val encoder: LensEncoder, labels: String, table: ByteArray) {
    private val index = decoder.decodeFromString<LabelIndex>(labels)
    private val values = FloatArray(index.rows * index.dim)
    private val rows: List<LensItem?>
    private val nothing = index.nothingRows.toSet()

    init {
        require(table.size == values.size * 4 && index.ids.size == index.rows) { "The label table is the wrong size" }
        ByteBuffer.wrap(table).order(ByteOrder.LITTLE_ENDIAN).asFloatBuffer().get(values)
        val items = catalog.search("").associateBy { it.id }
        rows = index.ids.mapIndexed { row, id ->
            if (row in nothing) null else requireNotNull(items[id]) { "The catalogue has no $id" }
        }
    }

    /** The likeliest things, best first. Empty when the picture shows no single thing. */
    fun read(pixels: IntArray): List<LensGuess> {
        val embedding = encoder.embed(pixels)
        val logits = DoubleArray(index.rows) { row ->
            var dot = 0f
            for (i in 0 until index.dim) dot += values[row * index.dim + i] * embedding[i]
            index.logitScale * dot
        }
        val top = logits.max()
        val shares = logits.map { exp(it - top) }
        val total = shares.sum()
        val order = shares.indices.sortedByDescending { shares[it] }
        if (order.first() in nothing) return emptyList()
        return order.asSequence()
            .mapNotNull { row -> rows[row]?.let { LensGuess(it, shares[row] / total) } }
            .takeWhile { it.confidence >= MINIMUM_GUESS }.take(GUESSES_PER_FRAME).toList()
    }

    @Serializable
    private data class LabelIndex(
        val dim: Int, val rows: Int, val ids: List<String>, val nothingRows: List<Int>, val logitScale: Double,
    )

    companion object {
        private val decoder = Json { ignoreUnknownKeys = true }
        private const val MINIMUM_GUESS = 0.01
        private const val GUESSES_PER_FRAME = 5
        private var loaded: LensRecognizer? = null

        /** Reads about 40 MB the first time, so call it off the main thread. Later calls return the same one. */
        @Synchronized
        fun load(open: (String) -> InputStream): LensRecognizer = loaded ?: LensRecognizer(
            open("catalog.json").bufferedReader().use { Catalog.load(it.readText()) },
            open("lens/encoder.bin").use(::LensEncoder),
            open("lens/LensLabels.json").bufferedReader().use { it.readText() },
            open("lens/LensLabels.f32").use { it.readBytes() },
        ).also { loaded = it }
    }
}

/**
 * The centre square of an RGBA frame, [side] frame pixels across, turned upright and shrunk to the encoder's size.
 * Each output pixel is the average of the frame pixels it covers. [rotation] is how far clockwise the frame has to
 * turn to be upright: 0, 90, 180 or 270.
 */
fun centreSquare(
    rgba: ByteBuffer, rowStride: Int, width: Int, height: Int, side: Int, rotation: Int, size: Int = LensEncoder.SIDE,
): IntArray {
    val square = side.coerceIn(1, minOf(width, height))
    val left = (width - square) / 2
    val top = (height - square) / 2
    val out = IntArray(size * size)
    for (y in 0 until size) {
        val fromY = top + y * square / size
        val toY = maxOf(fromY + 1, top + (y + 1) * square / size)
        for (x in 0 until size) {
            val fromX = left + x * square / size
            val toX = maxOf(fromX + 1, left + (x + 1) * square / size)
            var red = 0; var green = 0; var blue = 0
            for (sy in fromY until toY) for (sx in fromX until toX) {
                val at = sy * rowStride + sx * 4
                red += rgba.get(at).toInt() and 0xFF
                green += rgba.get(at + 1).toInt() and 0xFF
                blue += rgba.get(at + 2).toInt() and 0xFF
            }
            val count = (toY - fromY) * (toX - fromX)
            val colour = (red / count shl 16) or (green / count shl 8) or (blue / count)
            val last = size - 1
            out[when (rotation) {
                90 -> x * size + last - y
                180 -> (last - y) * size + last - x
                270 -> (last - x) * size + y
                else -> y * size + x
            }] = colour
        }
    }
    return out
}
