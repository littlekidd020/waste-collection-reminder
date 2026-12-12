package nz.bindaynz.app.core

import java.time.LocalDate
import java.time.ZonedDateTime

enum class ReminderKind(val suffix: String, val title: String) {
    EVENING("true", "Bins out tonight"),
    MORNING("false", "Collection today"),
    BRING_IN("bringIn", "Bring your bins in")
}

data class PlannedReminder(
    val date: ZonedDateTime,
    val collectionDate: LocalDate,
    val bins: List<BinType>,
    val kind: ReminderKind
) {
    val id get() = ReminderPlanner.identifier(collectionDate, kind)
}

object ReminderPlanner {
    fun identifier(collectionDate: LocalDate, kind: ReminderKind): String {
        val stamp = collectionDate.atStartOfDay(ScheduleEngine.zoneId).toEpochSecond()
        return "binday.$stamp.${kind.suffix}"
    }

    fun snoozeIdentifier(id: String) = id.removeSuffix(".snooze") + ".snooze"

    fun enabled(prefs: ReminderPreferences, date: LocalDate, kind: ReminderKind): Boolean {
        if (prefs.isPaused(date)) return false
        return when (kind) {
            ReminderKind.EVENING -> prefs.evening && prefs.binsOutOn != date
            ReminderKind.MORNING -> prefs.morning && prefs.binsOutOn != date
            ReminderKind.BRING_IN -> prefs.bringIn
        }
    }

    fun plan(
        zone: CollectionZone,
        preferences: ReminderPreferences,
        now: ZonedDateTime,
        limit: Int = 60
    ): List<PlannedReminder> {
        if (!preferences.isEnabled || limit <= 0 || !zone.isValid) return emptyList()
        val today = now.withZoneSameInstant(ScheduleEngine.zoneId).toLocalDate()
        val from = preferences.pausedUntil?.let { maxOf(today, it.plusDays(1)) } ?: today
        val result = mutableListOf<PlannedReminder>()
        val dates = ScheduleEngine.upcoming(zone, from, 400).map { it.date }.distinct()
        for (date in dates) {
            // Re-read all bins, even if the last day straddles the candidate limit.
            val bins = ScheduleEngine.bins(zone, date)
            val day = ReminderKind.entries.mapNotNull { kind ->
                if (!enabled(preferences, date, kind)) return@mapNotNull null
                val fire = when (kind) {
                    ReminderKind.EVENING -> date.minusDays(1).atTime(preferences.eveningTime)
                    ReminderKind.MORNING -> date.atTime(preferences.morningTime)
                    ReminderKind.BRING_IN -> date.atTime(preferences.bringInTime)
                }.atZone(ScheduleEngine.zoneId)
                if (fire.isAfter(now)) PlannedReminder(fire, date, bins, kind) else null
            }
            if (result.size + day.size > limit) break
            result += day
            if (result.size == limit) break
        }
        return result.sortedBy { it.date }
    }
}
