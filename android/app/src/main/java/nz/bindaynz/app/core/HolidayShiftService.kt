package nz.bindaynz.app.core

import java.time.LocalDate

data class PublicHoliday(
    val id: String,
    val name: String,
    val date: LocalDate,
    val anniversary: AnniversaryDay? = null
)

data class HolidayMove(val binType: BinType, val original: LocalDate, val replacement: LocalDate)

data class HolidaySuggestion(
    val holiday: PublicHoliday,
    val moves: List<HolidayMove>,
    val policy: HolidayPolicy
)

object HolidayShiftService {
    // Same verified season as HolidayShiftService.swift, reviewed 7 November 2026.
    // Observed Boxing Day is intentionally omitted until confirmed.
    val season = listOf(
        PublicHoliday("christmas-2026", "Christmas Day", LocalDate.of(2026, 12, 25)),
        PublicHoliday("new-year-2027", "New Year's Day", LocalDate.of(2027, 1, 1)),
        PublicHoliday("day-after-new-year-2027", "Day after New Year's Day", LocalDate.of(2027, 1, 4)),
        PublicHoliday("wellington-anniversary-2027", "Wellington Anniversary Day", LocalDate.of(2027, 1, 25), AnniversaryDay.WELLINGTON),
        PublicHoliday("auckland-anniversary-2027", "Auckland Anniversary Day", LocalDate.of(2027, 2, 1), AnniversaryDay.AUCKLAND),
        PublicHoliday("nelson-anniversary-2027", "Nelson Anniversary Day", LocalDate.of(2027, 2, 1), AnniversaryDay.NELSON),
        PublicHoliday("waitangi-2027", "Waitangi Day", LocalDate.of(2027, 2, 8)),
        PublicHoliday("taranaki-anniversary-2027", "Taranaki Anniversary Day", LocalDate.of(2027, 3, 8), AnniversaryDay.TARANAKI),
        PublicHoliday("otago-anniversary-2027", "Otago Anniversary Day", LocalDate.of(2027, 3, 22), AnniversaryDay.OTAGO),
        PublicHoliday("good-friday-2027", "Good Friday", LocalDate.of(2027, 3, 26)),
        PublicHoliday("easter-monday-2027", "Easter Monday", LocalDate.of(2027, 3, 29)),
        PublicHoliday("southland-anniversary-2027", "Southland Anniversary Day", LocalDate.of(2027, 3, 30), AnniversaryDay.SOUTHLAND),
        PublicHoliday("anzac-2027", "Anzac Day", LocalDate.of(2027, 4, 26)),
        PublicHoliday("kings-birthday-2027", "King's Birthday", LocalDate.of(2027, 6, 7)),
        PublicHoliday("matariki-2027", "Matariki", LocalDate.of(2027, 6, 25)),
        PublicHoliday("south-canterbury-anniversary-2027", "South Canterbury Anniversary Day", LocalDate.of(2027, 9, 27), AnniversaryDay.SOUTH_CANTERBURY),
        PublicHoliday("hawkes-bay-anniversary-2027", "Hawke's Bay Anniversary Day", LocalDate.of(2027, 10, 22), AnniversaryDay.HAWKES_BAY),
        PublicHoliday("labour-day-2027", "Labour Day", LocalDate.of(2027, 10, 25)),
        PublicHoliday("marlborough-anniversary-2027", "Marlborough Anniversary Day", LocalDate.of(2027, 11, 1), AnniversaryDay.MARLBOROUGH),
        PublicHoliday("canterbury-anniversary-2027", "Canterbury Anniversary Day", LocalDate.of(2027, 11, 12), AnniversaryDay.CANTERBURY),
        PublicHoliday("chatham-islands-anniversary-2027", "Chatham Islands Anniversary Day", LocalDate.of(2027, 11, 29), AnniversaryDay.CHATHAM_ISLANDS),
        PublicHoliday("westland-anniversary-2027", "Westland Anniversary Day", LocalDate.of(2027, 11, 29), AnniversaryDay.WESTLAND),
    )

    fun suggestions(
        zone: CollectionZone,
        council: Council,
        today: LocalDate,
        dismissed: Set<String> = emptySet()
    ): List<HolidaySuggestion> = season.mapNotNull { holiday ->
        if (holiday.id in dismissed ||
            (holiday.anniversary != null && holiday.anniversary != council.anniversary)
        ) return@mapNotNull null
        val end = ScheduleEngine.startOfWeek(holiday.date).plusDays(6)
        if (today !in holiday.date.minusDays(21)..end) return@mapNotNull null
        val moves = buildList {
            for (rule in zone.schedules) {
                var date = maxOf(today, holiday.date)
                while (date <= end) {
                    if (rule.isRegular(date) && rule.changes.none { it.originalDate == date }) {
                        add(HolidayMove(rule.binType, date, date.plusDays(1)))
                    }
                    date = date.plusDays(1)
                }
            }
        }
        if (moves.isEmpty()) null else HolidaySuggestion(holiday, moves, council.holidayPolicy)
    }

    fun applying(suggestion: HolidaySuggestion, zone: CollectionZone): CollectionZone? {
        if (!suggestion.policy.appliesAutomatically) return null
        val schedules = zone.schedules.map { rule ->
            val edits = suggestion.moves.filter { it.binType == rule.binType }
            val existing = rule.changes.filterNot { change -> edits.any { it.original == change.originalDate } }
            rule.copy(changes = existing + edits.map { CollectionDateChange(it.original, it.replacement) })
        }
        return zone.copy(schedules = schedules).takeIf { it.isValid }
    }
}
