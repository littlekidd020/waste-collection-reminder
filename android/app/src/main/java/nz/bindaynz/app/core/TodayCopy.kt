package nz.bindaynz.app.core

import java.time.*
import java.time.format.DateTimeFormatter
import java.time.temporal.ChronoUnit
import java.util.Locale

class TodayCopy(now: ZonedDateTime, date: LocalDate, bins: List<BinType>, atKerb: Boolean) {
    private val local = now.withZoneSameInstant(ScheduleEngine.zoneId)
    private val days = ChronoUnit.DAYS.between(local.toLocalDate(), date)
    val allowsKerb = days <= 1
    val relative = when {
        days <= 0 -> "Today"
        days == 1L -> "Tomorrow"
        else -> "In $days days"
    }
    val eyebrow = "$relative · ${plainDate(date)}"
    val verdict = when {
        atKerb -> "Done for tonight"
        days <= 0 -> "Collection today"
        days == 1L -> "Out tonight"
        else -> "Nothing tonight"
    }
    // The widget shows the upcoming bins even when there is nothing to put out tonight.
    val widgetLabel = if (days > 1) {
        WidgetLabel("Next · ${date.format(shortDay)}", relative)
    } else {
        WidgetLabel(date.format(shortDay), verdict)
    }

    data class WidgetLabel(val dateLine: String, val headline: String)

    val sentence = when {
        atKerb -> "They are at the kerb. Reminders for this collection are off."
        days <= 0 && local.hour < 12 -> "${list(bins)}. Have them out early."
        days <= 0 -> "${list(bins)}. Bring them in once they are emptied."
        days == 1L -> "${list(bins)}. Put them out tonight."
        else -> "Next: ${list(bins)} on ${date.format(weekday)}."
    }

    companion object {
        private val shortDay = DateTimeFormatter.ofPattern("EEE d MMM", Locale.ENGLISH)
        private val weekday = DateTimeFormatter.ofPattern("EEEE", Locale.ENGLISH)
        private val full = DateTimeFormatter.ofPattern("EEEE d MMMM", Locale.ENGLISH)

        fun plainDate(date: LocalDate): String = date.format(full)

        fun following(date: LocalDate, bins: List<BinType>) = "Then ${plainDate(date)}: ${list(bins)}."

        private fun join(words: List<String>): String =
            if (words.size < 2) words.firstOrNull().orEmpty()
            else words.dropLast(1).joinToString(", ") + " and " + words.last()

        fun list(bins: List<BinType>) = join(bins.mapIndexed { index, bin ->
            if (index == 0) bin.displayName else bin.displayName.lowercase(Locale.ENGLISH)
        })

        fun reminderTimes(prefs: ReminderPreferences) = join(buildList {
            if (prefs.evening) add(prefs.eveningTime)
            if (prefs.morning) add(prefs.morningTime)
            if (prefs.bringIn) add(prefs.bringInTime)
        }.map {
            val pattern = if (it.minute == 0) "h a" else "h:mm a"
            it.format(DateTimeFormatter.ofPattern(pattern, Locale.ENGLISH)).lowercase(Locale.ENGLISH)
        })
    }
}
