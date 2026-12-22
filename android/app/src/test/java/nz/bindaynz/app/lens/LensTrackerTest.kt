package nz.bindaynz.app.lens

import java.nio.ByteBuffer
import nz.bindaynz.app.core.Catalog
import nz.bindaynz.app.core.CouncilDirectory
import org.junit.Assert.assertArrayEquals
import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Test

class LensTrackerTest {
    private val catalog = Catalog.load(javaClass.getResourceAsStream("/catalog.json")!!.reader().readText())
    private fun item(id: String) = catalog.search("").first { it.id == id }
    private fun guesses(vararg pairs: Pair<String, Double>) = pairs.map { LensGuess(item(it.first), it.second) }
    private fun run(frames: List<List<LensGuess>>, interval: Double = 0.33): List<LensReading> {
        val tracker = LensTracker(catalog, CouncilDirectory.auckland)
        return frames.mapIndexed { i, frame -> tracker.add(frame, i * interval, interval) }
    }

    @Test fun sureOnTheThirdSteadyFrame() {
        val readings = run(List(3) { guesses("banana-skin" to 0.9, "glass-jar" to 0.05) })
        assertEquals(LensReading.Searching, readings[1])
        assertEquals(LensReading.Sure(item("banana-skin"), listOf(item("glass-jar"))), readings[2])
    }

    @Test fun sureWhenTheLeadersShareABin() {
        val last = run(List(3) { guesses("banana-skin" to 0.45, "apple-core" to 0.4) }).last()
        assertEquals(item("banana-skin"), (last as LensReading.Sure).item)
    }

    @Test fun offersCandidatesAfterSixUndecidedFrames() {
        val readings = run(List(6) { guesses("glass-jar" to 0.4, "banana-skin" to 0.35) })
        assertTrue(readings.take(5).all { it == LensReading.Searching })
        assertEquals(LensReading.Unsure(listOf(item("glass-jar"), item("banana-skin"))), readings.last())
    }

    @Test fun emptyFramesStartAgain() {
        val banana = guesses("banana-skin" to 0.9)
        val readings = run(listOf(banana, banana, emptyList(), emptyList(), banana, banana, banana))
        assertTrue(readings.dropLast(1).all { it == LensReading.Searching })
        assertTrue(readings.last() is LensReading.Sure)
    }

    @Test fun aSlowPhoneStillGetsAnswers() {
        assertTrue(run(List(3) { guesses("banana-skin" to 0.9) }, 1.5).last() is LensReading.Sure)
        val undecided = guesses("glass-jar" to 0.4, "banana-skin" to 0.35)
        assertTrue(run(List(6) { undecided }, 1.5).last() is LensReading.Unsure)
    }

    /** A 4 x 2 frame with padded rows. Its centre square is B C over F G, one byte each in red. */
    @Test fun centreSquareCropsAndTurnsUpright() {
        val frame = ByteBuffer.allocate(40)
        for (y in 0..1) for (x in 0..3) frame.put(y * 20 + x * 4, (y * 4 + x + 1).toByte())
        fun turned(rotation: Int) =
            centreSquare(frame, 20, 4, 2, 2, rotation, 2).map { it shr 16 }.toIntArray()
        assertArrayEquals(intArrayOf(2, 3, 6, 7), turned(0))
        assertArrayEquals(intArrayOf(6, 2, 7, 3), turned(90))
        assertArrayEquals(intArrayOf(7, 6, 3, 2), turned(180))
        assertArrayEquals(intArrayOf(3, 7, 2, 6), turned(270))
    }
}
