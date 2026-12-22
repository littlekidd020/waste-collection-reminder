package nz.bindaynz.app.lens

import java.io.Closeable
import java.io.DataInputStream
import java.io.InputStream
import java.nio.ByteBuffer
import java.nio.ByteOrder
import java.util.concurrent.Callable
import java.util.concurrent.Executors
import kotlin.math.abs
import kotlin.math.exp
import kotlin.math.max
import kotlin.math.sqrt

private const val WIDTH = 512
private const val HIDDEN = 2048
private const val LAYERS = 12
private const val HEADS = 8
private const val HEAD = WIDTH / HEADS
private const val GRID = 7
private const val TOKENS = GRID * GRID + 1
private const val PATCH = 32
private const val PATCH_VALUES = 3 * PATCH * PATCH

/**
 * TinyCLIP ViT-40M/32's image encoder in plain Kotlin: the weights iOS runs through Core ML, repacked by
 * `tools/convert_model.py`. Matrices are int8 with a scale per output row and each token is quantised as it
 * arrives, so nearly all the work is the int8 dot products in [dots], which ART and HotSpot both vectorise.
 * Not thread safe: call [embed] from one thread at a time.
 */
class LensEncoder(input: InputStream) : Closeable {
    private class Norm(val gain: FloatArray, val bias: FloatArray)
    private class Linear(val rows: Int, val cols: Int, val scale: FloatArray, val weight: ByteArray, val bias: FloatArray?)
    private class Layer(
        val norm1: Norm, val query: Linear, val key: Linear, val value: Linear, val out: Linear,
        val norm2: Norm, val up: Linear, val down: Linear,
    )

    private val patch: Linear
    private val classToken: FloatArray
    private val positions: FloatArray
    private val before: Norm
    private val layers: List<Layer>
    private val after: Norm
    private val projection: Linear

    init {
        val data = DataInputStream(input.buffered(1 shl 16))
        fun bytes(count: Int) = ByteArray(count).also(data::readFully)
        fun floats(count: Int) = FloatArray(count).also {
            ByteBuffer.wrap(bytes(count * 4)).order(ByteOrder.LITTLE_ENDIAN).asFloatBuffer().get(it)
        }
        fun norm() = Norm(floats(WIDTH), floats(WIDTH))
        fun linear(rows: Int, cols: Int, bias: Boolean = true) =
            Linear(rows, cols, floats(rows), bytes(rows * cols), if (bias) floats(rows) else null)
        require(String(bytes(8), Charsets.US_ASCII) == "LENS0001") { "Not a lens encoder file" }
        patch = linear(WIDTH, PATCH_VALUES, bias = false)
        classToken = floats(WIDTH)
        positions = floats(TOKENS * WIDTH)
        before = norm()
        layers = List(LAYERS) {
            Layer(
                norm(), linear(WIDTH, WIDTH), linear(WIDTH, WIDTH), linear(WIDTH, WIDTH), linear(WIDTH, WIDTH),
                norm(), linear(HIDDEN, WIDTH), linear(WIDTH, HIDDEN),
            )
        }
        after = norm()
        projection = linear(WIDTH, WIDTH, bias = false)
        require(data.read() == -1) { "The lens encoder file is longer than expected" }
    }

    private val threads = Runtime.getRuntime().availableProcessors().coerceIn(1, 4)
    private val pool = Executors.newFixedThreadPool(threads) { Thread(it, "lens").apply { isDaemon = true } }

    /** The unit-length embedding of a [SIDE] x [SIDE] picture, row by row as 0xRRGGBB (alpha is ignored). */
    fun embed(pixels: IntArray): FloatArray {
        require(pixels.size == SIDE * SIDE)
        val x = FloatArray(TOKENS * WIDTH)
        classToken.copyInto(x)
        apply(patch, patches(pixels), TOKENS - 1).copyInto(x, WIDTH)
        for (i in x.indices) x[i] += positions[i]
        normalise(before, x)

        for (layer in layers) {
            val a = x.copyOf()
            normalise(layer.norm1, a)
            add(x, apply(layer.out, attend(layer, a), TOKENS))
            val b = x.copyOf()
            normalise(layer.norm2, b)
            val h = apply(layer.up, b, TOKENS)
            for (i in h.indices) h[i] = gelu(h[i])
            add(x, apply(layer.down, h, TOKENS))
        }

        val first = x.copyOf(WIDTH)
        normalise(after, first)
        val result = apply(projection, first, 1)
        var sum = 0f
        for (v in result) sum += v * v
        val length = sqrt(sum)
        for (i in result.indices) result[i] /= length
        return result
    }

    override fun close() { pool.shutdown() }

    /** Each 32 x 32 patch as red, green, then blue values, scaled the way CLIP was trained. */
    private fun patches(pixels: IntArray): FloatArray {
        val out = FloatArray((TOKENS - 1) * PATCH_VALUES)
        for (channel in 0 until 3) {
            val shift = 16 - 8 * channel
            for (y in 0 until SIDE) for (x in 0 until SIDE) {
                val value = (pixels[y * SIDE + x] shr shift and 0xFF) / 255f
                val token = y / PATCH * GRID + x / PATCH
                out[token * PATCH_VALUES + channel * PATCH * PATCH + y % PATCH * PATCH + x % PATCH] =
                    (value - MEAN[channel]) / DEVIATION[channel]
            }
        }
        return out
    }

    private fun attend(layer: Layer, x: FloatArray): FloatArray {
        val q = apply(layer.query, x, TOKENS)
        val k = apply(layer.key, x, TOKENS)
        val v = apply(layer.value, x, TOKENS)
        val out = FloatArray(TOKENS * WIDTH)
        val scale = 1 / sqrt(HEAD.toFloat())
        val weights = FloatArray(TOKENS)
        for (head in 0 until HEADS) for (t in 0 until TOKENS) {
            val at = t * WIDTH + head * HEAD
            var top = Float.NEGATIVE_INFINITY
            for (s in 0 until TOKENS) {
                val from = s * WIDTH + head * HEAD
                var sum = 0f
                for (i in 0 until HEAD) sum += q[at + i] * k[from + i]
                weights[s] = sum * scale
                top = max(top, weights[s])
            }
            var total = 0f
            for (s in 0 until TOKENS) {
                weights[s] = exp(weights[s] - top)
                total += weights[s]
            }
            for (s in 0 until TOKENS) addScaled(out, at, v, s * WIDTH + head * HEAD, HEAD, weights[s] / total)
        }
        return out
    }

    /** The layer applied to each of [tokens] rows of [x]. */
    private fun apply(layer: Linear, x: FloatArray, tokens: Int): FloatArray {
        val cols = layer.cols
        val quantised = ByteArray(tokens * cols)
        val scales = FloatArray(tokens) { quantise(x, it * cols, cols, quantised) }
        val sums = IntArray(tokens * layer.rows)
        fun rows(from: Int, to: Int) = dots(layer.weight, from, to, quantised, tokens, cols, sums)
        if (tokens == 1 || threads == 1) {
            rows(0, layer.rows)
        } else {
            // More slices than threads, so a phone's fast cores take more of them than its slow ones.
            val slice = layer.rows / (threads * 4)
            pool.invokeAll((0 until layer.rows step slice).map { from ->
                Callable { rows(from, minOf(from + slice, layer.rows)) }
            }).forEach { it.get() }
        }
        val out = FloatArray(tokens * layer.rows)
        for (r in 0 until layer.rows) {
            val scale = layer.scale[r]
            val bias = layer.bias?.get(r) ?: 0f
            for (t in 0 until tokens) out[t * layer.rows + r] = sums[r * tokens + t] * scale * scales[t] + bias
        }
        return out
    }

    companion object {
        const val SIDE = GRID * PATCH
        private val MEAN = floatArrayOf(0.48145466f, 0.4578275f, 0.40821073f)
        private val DEVIATION = floatArrayOf(0.26862954f, 0.26130258f, 0.27577711f)

        /** One token to int8, symmetric. Returns the scale that undoes it. */
        private fun quantise(x: FloatArray, at: Int, count: Int, into: ByteArray): Float {
            var peak = 0f
            for (i in at until at + count) peak = max(peak, abs(x[i]))
            if (peak == 0f) return 0f
            val inverse = 127f / peak
            // Adding 128.5 before cutting to a whole number rounds to nearest for negatives too.
            for (i in at until at + count) into[i] = ((x[i] * inverse + 128.5f).toInt() - 128).toByte()
            return peak / 127f
        }

        /**
         * Weight rows [from] until [to] times every token, into [sums] by row and then token. Nearly all the time goes
         * here. Keep the inner loop this simple: ART turns it into SIMD dot products, and an unrolled version that it
         * could not recognise measured four times slower.
         */
        @JvmStatic
        private fun dots(weight: ByteArray, from: Int, to: Int, x: ByteArray, tokens: Int, cols: Int, sums: IntArray) {
            for (r in from until to) {
                val row = r * cols
                for (t in 0 until tokens) {
                    val token = t * cols
                    var sum = 0
                    for (i in 0 until cols) sum += weight[row + i] * x[token + i]
                    sums[r * tokens + t] = sum
                }
            }
        }

        private fun addScaled(into: FloatArray, at: Int, x: FloatArray, from: Int, count: Int, scale: Float) {
            for (i in 0 until count) into[at + i] += x[from + i] * scale
        }

        private fun add(into: FloatArray, x: FloatArray) {
            for (i in into.indices) into[i] += x[i]
        }

        private fun normalise(norm: Norm, x: FloatArray) {
            for (at in x.indices step WIDTH) {
                var mean = 0f
                for (i in 0 until WIDTH) mean += x[at + i]
                mean /= WIDTH
                var variance = 0f
                for (i in 0 until WIDTH) { val d = x[at + i] - mean; variance += d * d }
                val inverse = 1 / sqrt(variance / WIDTH + 1e-5f)
                for (i in 0 until WIDTH) x[at + i] = (x[at + i] - mean) * inverse * norm.gain[i] + norm.bias[i]
            }
        }

        // Exact GELU read from a table with linear interpolation: 1.2 million of these per picture.
        private const val GELU_LIMIT = 6f
        private const val GELU_STEPS = 256
        private val geluTable = FloatArray((2 * GELU_LIMIT * GELU_STEPS).toInt() + 2) {
            val x = it.toDouble() / GELU_STEPS - GELU_LIMIT
            // Abramowitz and Stegun 7.1.26, good to 1.5e-7.
            val z = abs(x) / sqrt(2.0)
            val t = 1 / (1 + 0.3275911 * z)
            val tail = t * (0.254829592 + t * (-0.284496736 + t * (1.421413741 + t * (-1.453152027 + t * 1.061405429)))) *
                exp(-z * z)
            (x * if (x >= 0) 1 - tail / 2 else tail / 2).toFloat()
        }

        private fun gelu(x: Float): Float {
            if (x <= -GELU_LIMIT) return 0f
            if (x >= GELU_LIMIT) return x
            val at = (x + GELU_LIMIT) * GELU_STEPS
            val i = at.toInt()
            return geluTable[i] + (geluTable[i + 1] - geluTable[i]) * (at - i)
        }
    }
}
