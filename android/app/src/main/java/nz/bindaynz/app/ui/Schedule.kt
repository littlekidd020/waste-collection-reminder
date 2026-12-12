package nz.bindaynz.app.ui

import androidx.compose.foundation.*
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.outlined.*
import androidx.compose.material3.*
import androidx.compose.runtime.*
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.ui.*
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.input.nestedscroll.nestedScroll
import androidx.compose.ui.semantics.*
import androidx.compose.ui.unit.*
import java.time.*
import java.time.format.DateTimeFormatter
import java.util.Locale
import nz.bindaynz.app.Edit
import nz.bindaynz.app.core.*

@OptIn(ExperimentalMaterial3Api::class)
@Composable
fun Schedule(profile: UserProfile, council: Council, now: ZonedDateTime, allowed: Boolean, edit: Edit, settings: () -> Unit) {
    val today = now.toLocalDate()
    val zone = profile.zone
    var date by rememberSaveable(today, zone) {
        mutableStateOf(ScheduleEngine.upcoming(zone, today, 1).first().date)
    }
    val month = YearMonth.from(date)
    val scroll = TopAppBarDefaults.exitUntilCollapsedScrollBehavior()
    val sheet = rememberBottomSheetScaffoldState()
    val colors = MaterialTheme.colorScheme
    BoxWithConstraints(Modifier.fillMaxSize()) {
        BottomSheetScaffold(
            modifier = Modifier.nestedScroll(scroll.nestedScrollConnection),
            scaffoldState = sheet,
            sheetPeekHeight = minOf(244.dp, maxHeight * .34f),
            sheetContainerColor = colors.surfaceContainer,
            sheetContentColor = colors.onSurface,
            sheetContent = {
                Column(Modifier.fillMaxWidth().verticalScroll(rememberScrollState())
                    .padding(start = 24.dp, end = 24.dp, bottom = 26.dp)) {
                    val bins = ScheduleEngine.bins(zone, date)
                    Eyebrow(TodayCopy.plainDate(date))
                    if (bins.isEmpty()) {
                        Text("No collection", style = MaterialTheme.typography.headlineMedium)
                        Spacer(Modifier.height(108.dp))
                    } else {
                        val copy = TodayCopy(now, date, bins, profile.reminders.binsOutOn == date)
                        Row(verticalAlignment = Alignment.CenterVertically) {
                            Column(Modifier.weight(1.2f), verticalArrangement = Arrangement.spacedBy(6.dp)) {
                                Text(when {
                                    date < today -> "Collected"
                                    date > today.plusDays(1) -> copy.relative
                                    else -> copy.verdict
                                }, style = MaterialTheme.typography.headlineMedium, letterSpacing = (-1).sp)
                                bins.forEach {
                                    Row(verticalAlignment = Alignment.CenterVertically) {
                                        Lid(it)
                                        Text(it.displayName, Modifier.padding(start = 8.dp))
                                    }
                                }
                            }
                            Stage(bins, Modifier.weight(1f).height(137.dp))
                        }
                        HorizontalDivider()
                        if (date >= today) AlarmLine(profile.reminders, date, allowed, settings, date == today.plusDays(1))
                    }
                    HolidayChanges(profile, council, today, edit)
                }
            },
            topBar = {
                LargeTopAppBar(
                    title = { Text("Schedule") },
                    actions = { TextButton({ date = today }) { Text("Today") } },
                    scrollBehavior = scroll,
                    windowInsets = WindowInsets(0, 0, 0, 0)
                )
            }
        ) { inset ->
            Column(Modifier.fillMaxSize().verticalScroll(rememberScrollState()).padding(inset)
                .padding(horizontal = 12.dp)) {
                Row(verticalAlignment = Alignment.CenterVertically) {
                    Text(month.format(DateTimeFormatter.ofPattern("MMMM yyyy", Locale.ENGLISH)),
                        Modifier.weight(1f).padding(start = 10.dp), style = MaterialTheme.typography.headlineMedium)
                    IconButton({ date = date.minusMonths(1) }) { Icon(Icons.Outlined.KeyboardArrowLeft, "Previous month") }
                    IconButton({ date = date.plusMonths(1) }) { Icon(Icons.Outlined.KeyboardArrowRight, "Next month") }
                }
                Row(Modifier.padding(vertical = 10.dp)) {
                    "MTWTFSS".forEach {
                        Box(Modifier.weight(1f), contentAlignment = Alignment.Center) {
                            Text(it.toString(), style = MaterialTheme.typography.labelMedium, color = colors.onSurfaceVariant)
                        }
                    }
                }
                val start = ScheduleEngine.startOfWeek(month.atDay(1))
                val rows = (month.atDay(1).dayOfWeek.value - 1 + month.lengthOfMonth() + 6) / 7
                repeat(rows) { week ->
                    Row {
                        repeat(7) { weekday ->
                            val day = start.plusDays(week * 7L + weekday)
                            val bins = ScheduleEngine.bins(zone, day)
                            val active = day == date
                            Column(
                                Modifier.weight(1f).heightIn(min = 58.dp).clickable { date = day }
                                    .clearAndSetSemantics {
                                        contentDescription = TodayCopy.plainDate(day) +
                                            (if (day == today) ", today" else "") + ", " +
                                            (if (bins.isEmpty()) "No collection" else TodayCopy.list(bins))
                                        selected = active
                                        onClick { date = day; true }
                                    }, horizontalAlignment = Alignment.CenterHorizontally
                            ) {
                                val circle = Modifier.size(39.dp).clip(CircleShape)
                                    .background(if (active) colors.primary else Color.Transparent)
                                Box(if (day == today && !active) circle.border(1.5.dp, colors.primary, CircleShape)
                                    else circle, contentAlignment = Alignment.Center) {
                                    Text(day.dayOfMonth.toString(), color = when {
                                        active -> colors.onPrimary
                                        day < today || day.month != month.month -> colors.onSurfaceVariant
                                        else -> colors.onSurface
                                    })
                                }
                                Row(Modifier.padding(top = 4.dp), horizontalArrangement = Arrangement.spacedBy(2.dp)) {
                                    bins.forEach { Lid(it, if (bins.size > 3) 5.dp else 8.dp) }
                                }
                            }
                        }
                    }
                }
            }
        }
    }
}

@Composable
private fun HolidayChanges(profile: UserProfile, council: Council, today: LocalDate, edit: Edit) {
    HolidayShiftService.suggestions(profile.zone, council, today).forEach { suggestion ->
        HorizontalDivider()
        Text(suggestion.holiday.name, Modifier.padding(top = 14.dp), style = MaterialTheme.typography.titleMedium)
        GuideLink("Check ${council.name} holiday dates", suggestion.policy.sourceUrl)
        if (suggestion.policy.appliesAutomatically) {
            suggestion.moves.forEach {
                Text("${it.binType.displayName} · ${TodayCopy.plainDate(it.original)} → ${TodayCopy.plainDate(it.replacement)}")
            }
            Button({
                edit { p -> HolidayShiftService.applying(suggestion, p.zone)?.let { p.copy(zone = it) } ?: p }
            }) { Text("Apply one-day shift") }
        }
    }
}
