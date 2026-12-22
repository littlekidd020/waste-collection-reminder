package nz.bindaynz.app.lens

import nz.bindaynz.app.core.*

sealed interface LensReading {
    data object Searching : LensReading
    /** [others] are the runners-up, for "Not this?". */
    data class Sure(val item: LensItem, val others: List<LensItem>) : LensReading
    data class Unsure(val items: List<LensItem>) : LensReading
}

/**
 * Adds up frame readings until the view is steady. A port of LensCore's `LensTracker` with its measured thresholds.
 * Each frame votes for the things it saw. It is sure when one thing clearly leads, or when the leading things would
 * all go in the same bins for this council.
 */
class LensTracker(private val catalog: Catalog, private val council: Council) {
    private class Frame(val at: Double, val guesses: List<LensGuess>)

    private val frames = ArrayDeque<Frame>()
    private var emptyStreak = 0
    private val signatures = HashMap<String, String>()

    /**
     * One frame's guesses, taken at [seconds]. [interval] is the time between readings: a slow phone gets a longer
     * memory, or it could never collect enough frames to answer.
     */
    fun add(guesses: List<LensGuess>, seconds: Double, interval: Double): LensReading {
        frames.lastOrNull()?.let { if (seconds < it.at || seconds - it.at > maxOf(MAX_GAP, interval * 3)) frames.clear() }
        if (guesses.isEmpty()) {
            if (++emptyStreak >= EMPTY_FRAMES_TO_RESET) frames.clear() else frames.addLast(Frame(seconds, guesses))
            return LensReading.Searching
        }
        emptyStreak = 0
        frames.addLast(Frame(seconds, guesses))
        val window = maxOf(WINDOW, interval * (UNSURE_STEADY_FRAMES + 1))
        frames.removeAll { it.at < seconds - window }

        val recent = frames.takeLast(STEADY_FRAMES)
        if (recent.size < STEADY_FRAMES || recent.any { it.guesses.isEmpty() }) return LensReading.Searching

        val votes = LinkedHashMap<LensItem, Double>()
        for (frame in frames) for (guess in frame.guesses) votes.merge(guess.item, guess.confidence, Double::plus)
        // The sort is stable, so on a tie the thing seen first leads.
        val ranked = votes.entries.sortedByDescending { it.value }
        val leader = ranked.first()
        if (recent.count { frame -> frame.guesses.take(3).any { it.item == leader.key } } < LEADER_PRESENCE) {
            return LensReading.Searching
        }
        val seen = frames.count { it.guesses.isNotEmpty() }
        val candidates = ranked.takeWhile { it.value >= leader.value * CANDIDATE_SHARE }
        val clearLead = ranked.size == 1 || leader.value >= ranked[1].value * CLEAR_LEAD_RATIO
        val agree = candidates.map { signature(it.key) }.distinct().size == 1
        if (leader.value / seen >= SURE && (clearLead || agree) || agree && candidates.sumOf { it.value } / seen >= SURE) {
            return LensReading.Sure(leader.key, ranked.drop(1).take(UNSURE_CANDIDATES).map { it.key })
        }
        val steady = frames.reversed().takeWhile { frame -> frame.guesses.any { it.item == leader.key } }.size
        if (steady < UNSURE_STEADY_FRAMES) return LensReading.Searching
        return LensReading.Unsure(ranked.take(UNSURE_CANDIDATES).map { it.key })
    }

    /** Where a thing's parts go for this council over every answer. Equal signatures, equal verdicts. */
    private fun signature(item: LensItem): String = signatures.getOrPut(item.id) {
        fun walk(answers: Map<String, Boolean>): String = when (val outcome = catalog.outcome(item, council, answers)) {
            is LensVerdict -> outcome.parts.joinToString(",") { "${it.id}>${it.bin?.name ?: "off:${it.dropOff?.id}"}" }
            is LensQuestion ->
                "${outcome.id}?(${walk(answers + (outcome.id to true))})(${walk(answers + (outcome.id to false))})"
        }
        walk(emptyMap())
    }

    /** The bases for these numbers are in LensCore's `Thresholds.swift`. Keep the two in step. */
    private companion object {
        const val WINDOW = 2.0
        const val MAX_GAP = 1.0
        const val STEADY_FRAMES = 3
        const val UNSURE_STEADY_FRAMES = 6
        const val LEADER_PRESENCE = 2
        const val EMPTY_FRAMES_TO_RESET = 2
        const val CANDIDATE_SHARE = 0.5
        const val CLEAR_LEAD_RATIO = 2.0
        const val SURE = 0.75
        const val UNSURE_CANDIDATES = 3
    }
}
