@file:UseSerializers(DateSerializer::class, TimeSerializer::class)

package nz.bindaynz.app.core

import java.time.*
import java.time.temporal.ChronoUnit
import kotlinx.serialization.*
import kotlinx.serialization.descriptors.*
import kotlinx.serialization.encoding.*

object DateSerializer : KSerializer<LocalDate> {
    override val descriptor = PrimitiveSerialDescriptor("LocalDate", PrimitiveKind.STRING)
    override fun serialize(encoder: Encoder, value: LocalDate) = encoder.encodeString(value.toString())
    override fun deserialize(decoder: Decoder): LocalDate = LocalDate.parse(decoder.decodeString())
}

object TimeSerializer : KSerializer<LocalTime> {
    override val descriptor = PrimitiveSerialDescriptor("LocalTime", PrimitiveKind.STRING)
    override fun serialize(encoder: Encoder, value: LocalTime) = encoder.encodeString(value.toString())
    override fun deserialize(decoder: Decoder): LocalTime = LocalTime.parse(decoder.decodeString())
}

@Serializable
data class UserProfile(
    val councilId: String,
    val zone: CollectionZone,
    val reminders: ReminderPreferences = ReminderPreferences()
)

@Serializable
data class ReminderPreferences(
    val evening: Boolean = true,
    val morning: Boolean = true,
    val bringIn: Boolean = false,
    val eveningTime: LocalTime = LocalTime.of(19, 0),
    val morningTime: LocalTime = LocalTime.of(7, 0),
    val bringInTime: LocalTime = LocalTime.of(18, 0),
    val pausedUntil: LocalDate? = null,
    val binsOutOn: LocalDate? = null
) {
    val isEnabled get() = evening || morning || bringIn
    fun isPaused(date: LocalDate) = pausedUntil != null && date <= pausedUntil
}

enum class Frequency(val intervalDays: Long) { WEEKLY(7), FORTNIGHTLY(14) }

@Serializable
data class CollectionDateChange(val originalDate: LocalDate, val replacementDate: LocalDate?)

@Serializable
data class CollectionSchedule(
    val binType: BinType,
    val frequency: Frequency,
    val anchorDate: LocalDate,
    val changes: List<CollectionDateChange> = emptyList(),
    val id: String = binType.name
) {
    fun isRegular(date: LocalDate) =
        date >= anchorDate && ChronoUnit.DAYS.between(anchorDate, date) % frequency.intervalDays == 0L

    val isValid: Boolean get() {
        if (id.isEmpty() || binType == BinType.INORGANIC) return false
        val originals = changes.map { it.originalDate }.toSet()
        val replacements = changes.mapNotNull { it.replacementDate }
        return originals.size == changes.size && originals.all(::isRegular) &&
            replacements.distinct().size == replacements.size &&
            replacements.all { it >= anchorDate && (!isRegular(it) || it in originals) }
    }

    fun collects(date: LocalDate) = changes.any { it.replacementDate == date } ||
        (isRegular(date) && changes.none { it.originalDate == date })
}

@Serializable
data class CollectionZone(
    val schedules: List<CollectionSchedule>,
    val id: String = "manual",
    val name: String = "Manual",
    val suburbs: List<String> = emptyList()
) {
    val isValid get() = schedules.isNotEmpty() && schedules.all { it.isValid } &&
        schedules.distinctBy { it.binType }.size == schedules.size
}

data class UpcomingCollection(val binType: BinType, val date: LocalDate)

object ScheduleEngine {
    val zoneId: ZoneId = ZoneId.of("Pacific/Auckland")

    fun startOfWeek(date: LocalDate): LocalDate = date.with(DayOfWeek.MONDAY)

    fun bins(zone: CollectionZone, date: LocalDate): List<BinType> =
        if (!zone.isValid) emptyList() else binsOnValidZone(zone, date)

    private fun binsOnValidZone(zone: CollectionZone, date: LocalDate) =
        zone.schedules.filter { it.collects(date) }.map { it.binType }.sorted()

    fun upcoming(zone: CollectionZone, from: LocalDate, count: Int): List<UpcomingCollection> {
        if (count <= 0 || !zone.isValid) return emptyList()
        val candidates = sortedSetOf<LocalDate>()
        for (rule in zone.schedules) {
            val step = rule.frequency.intervalDays
            val elapsed = ChronoUnit.DAYS.between(rule.anchorDate, from).coerceAtLeast(0L)
            val first = rule.anchorDate.plusDays((elapsed + step - 1) / step * step)
            // Allow one extra candidate per removed occurrence, including cancelled days.
            repeat(count + rule.changes.size) { candidates.add(first.plusDays(it * step)) }
            for (change in rule.changes) {
                val replacement = change.replacementDate ?: continue
                if (replacement >= from) candidates.add(replacement)
            }
        }
        return candidates.asSequence()
            .flatMap { date -> binsOnValidZone(zone, date).map { UpcomingCollection(it, date) } }
            .take(count).toList()
    }

    fun month(zone: CollectionZone, month: YearMonth): Map<Int, List<BinType>> = buildMap {
        if (zone.isValid) for (day in 1..month.lengthOfMonth()) {
            val bins = binsOnValidZone(zone, month.atDay(day))
            if (bins.isNotEmpty()) put(day, bins)
        }
    }
}
