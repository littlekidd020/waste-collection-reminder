package nz.bindaynz.app.core

import java.time.*
import kotlinx.serialization.encodeToString
import kotlinx.serialization.json.Json
import org.junit.Assert.*
import org.junit.Test

class ScheduleEngineTest {
    private val tuesday = LocalDate.of(2026, 12, 15)
    private val weekly = CollectionSchedule(BinType.RUBBISH, Frequency.WEEKLY, tuesday)
    private val fortnightly = CollectionSchedule(BinType.RECYCLING, Frequency.FORTNIGHTLY, tuesday)
    private val zone = CollectionZone(listOf(fortnightly, weekly))
    private val both = listOf(BinType.RUBBISH, BinType.RECYCLING)
    private val monday = tuesday.minusDays(1).atTime(18, 0).atZone(ScheduleEngine.zoneId)

    @Test fun anchorsAreInclusiveAndMonthContainsOnlyCollectionDays() {
        assertEquals(tuesday.minusDays(1), ScheduleEngine.startOfWeek(tuesday.plusDays(5)))
        assertEquals(
            mapOf(15 to both, 22 to listOf(BinType.RUBBISH), 29 to both),
            ScheduleEngine.month(zone, YearMonth.from(tuesday))
        )
        assertEquals(
            listOf(UpcomingCollection(BinType.RUBBISH, tuesday), UpcomingCollection(BinType.RECYCLING, tuesday)),
            ScheduleEngine.upcoming(zone, tuesday.minusWeeks(4), 2)
        )
        assertEquals(both, ScheduleEngine.bins(zone, tuesday.plusWeeks(104)))
    }

    @Test fun movesAndCancellationsDoNotChangeTheAnchor() {
        val changed = CollectionZone(listOf(weekly.copy(changes = listOf(
            CollectionDateChange(tuesday, null),
            CollectionDateChange(tuesday.plusWeeks(1), tuesday.plusDays(11))
        ))))
        assertEquals(
            listOf(tuesday.plusDays(11), tuesday.plusWeeks(2)),
            ScheduleEngine.upcoming(changed, tuesday, 2).map { it.date }
        )
        assertTrue(ScheduleEngine.bins(changed, tuesday.plusWeeks(1)).isEmpty())
        val collision = weekly.copy(changes = listOf(CollectionDateChange(tuesday, tuesday.plusWeeks(1))))
        assertFalse(collision.isValid)
        assertFalse(CollectionZone(listOf(weekly, weekly)).isValid)
    }

    @Test fun weeklyRemindersKeepAucklandWallTimeAcrossBothDstChanges() {
        for ((date, hours) in listOf(LocalDate.of(2026, 9, 22) to 167L, LocalDate.of(2027, 3, 30) to 169L)) {
            val localZone = CollectionZone(listOf(weekly.copy(anchorDate = date)))
            val now = date.atStartOfDay(ScheduleEngine.zoneId).withZoneSameInstant(ZoneOffset.UTC)
            val plan = ReminderPlanner.plan(localZone, ReminderPreferences(evening = false), now, 2)
            assertEquals(listOf(date, date.plusWeeks(1)), plan.map { it.collectionDate })
            assertTrue(plan.all { it.date.zone.id == "Pacific/Auckland" && it.date.hour == 7 })
            assertEquals(hours, Duration.between(plan.first().date, plan.last().date).toHours())
        }
    }

    @Test fun remindersAreGroupedAndNeverSplitADayAtTheLimit() {
        val plan = ReminderPlanner.plan(zone, ReminderPreferences(bringIn = true), monday, 5)
        val stamp = tuesday.atStartOfDay(ScheduleEngine.zoneId).toEpochSecond()
        assertEquals(listOf("binday.$stamp.true", "binday.$stamp.false", "binday.$stamp.bringIn"), plan.map { it.id })
        assertEquals(listOf(19, 7, 18), plan.map { it.date.hour })
        assertTrue(plan.all { it.bins == both })
        assertEquals(monday.toLocalDate(), plan.first().date.toLocalDate())
        val snooze = ReminderPlanner.snoozeIdentifier(plan.first().id)
        assertEquals("binday.$stamp.true.snooze", ReminderPlanner.snoozeIdentifier(snooze))
    }

    @Test fun doneRetainsBringInWhilePauseSuppressesAllAndPastRemindersStayPast() {
        val done = ReminderPreferences(bringIn = true, binsOutOn = tuesday)
        assertEquals(ReminderKind.BRING_IN, ReminderPlanner.plan(zone, done, monday, 1).single().kind)
        val paused = done.copy(pausedUntil = tuesday)
        assertEquals(tuesday.plusWeeks(1), ReminderPlanner.plan(zone, paused, monday).first().collectionDate)
        val atSeven = monday.plusHours(1)
        assertEquals(ReminderKind.MORNING, ReminderPlanner.plan(zone, ReminderPreferences(), atSeven).first().kind)
    }

    @Test fun profileRoundTripsDatesTimesAndChanges() {
        val schedule = weekly.copy(changes = listOf(CollectionDateChange(tuesday, tuesday.plusDays(1))))
        val profile = UserProfile("auckland-council", CollectionZone(listOf(schedule)),
            ReminderPreferences(morningTime = LocalTime.of(6, 15), binsOutOn = tuesday))
        val json = Json.encodeToString(profile)
        assertTrue(json.contains("2026-12-15"))
        assertEquals(profile, Json.decodeFromString<UserProfile>(json))
    }

    @Test fun holidayMovesRequireVerifiedPolicyAndSkipExistingChanges() {
        val council = CouncilDirectory.auckland
        val newYear = LocalDate.of(2027, 1, 1)
        val rule = weekly.copy(anchorDate = newYear)
        val friday = CollectionZone(listOf(rule))
        val suggestion = HolidayShiftService.suggestions(friday, council, newYear)
            .single { it.holiday.date == newYear }
        val policy = HolidayPolicy(false, council.website)
        assertNull(HolidayShiftService.applying(suggestion.copy(policy = policy), friday))
        val moved = HolidayShiftService.applying(suggestion.copy(policy = policy.copy(appliesAutomatically = true)), friday)!!
        assertEquals(listOf(rule.binType), ScheduleEngine.bins(moved, newYear.plusDays(1)))
        assertFalse(HolidayShiftService.suggestions(moved, council, newYear).any { it.holiday.date == newYear })
    }

    @Test fun widgetDistinguishesTheNextCollectionFromTonight() {
        fun label(daysBefore: Long, out: Boolean = false) =
            TodayCopy(monday.plusDays(1 - daysBefore).withZoneSameInstant(ZoneOffset.UTC),
                tuesday, both, out).widgetLabel

        assertEquals(TodayCopy.WidgetLabel("Next · Tue 15 Dec", "In 3 days"), label(3))
        assertEquals(TodayCopy.WidgetLabel("Tue 15 Dec", "Out tonight"), label(1))
        assertEquals("Done for tonight", label(1, out = true).headline)
        assertEquals("Collection today", label(0).headline)
    }

    @Test fun todayUsesAucklandClockAndEnglishCopy() {
        val copy = TodayCopy(monday, tuesday, both, false)
        assertEquals("Out tonight", copy.verdict)
        assertEquals("Tomorrow · Tuesday 15 December", copy.eyebrow)
        assertEquals("Rubbish and recycling. Put them out tonight.", copy.sentence)
        val afternoon = monday.plusHours(18).withZoneSameInstant(ZoneOffset.UTC)
        assertEquals("Rubbish and recycling. Bring them in once they are emptied.",
            TodayCopy(afternoon, tuesday, both, false).sentence)
    }
}
