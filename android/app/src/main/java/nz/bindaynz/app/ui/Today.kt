package nz.bindaynz.app.ui

import androidx.compose.foundation.*
import androidx.compose.foundation.layout.*
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.automirrored.outlined.KeyboardArrowRight
import androidx.compose.material.icons.outlined.*
import androidx.compose.material3.*
import androidx.compose.runtime.*
import androidx.compose.ui.*
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.*
import java.time.*
import java.time.format.DateTimeFormatter
import java.util.Locale
import nz.bindaynz.app.Edit
import nz.bindaynz.app.core.*

@Composable
fun Eyebrow(text: String) {
    Text(text.uppercase(Locale.ENGLISH), style = MaterialTheme.typography.labelMedium,
        color = MaterialTheme.colorScheme.onSurfaceVariant, letterSpacing = 1.25.sp, fontWeight = FontWeight.Bold)
}

@Composable
fun AlarmLine(p: ReminderPreferences, date: LocalDate, allowed: Boolean, settings: () -> Unit, tonight: Boolean = false) {
    val times = buildList {
        if (ReminderPlanner.enabled(p, date, ReminderKind.EVENING))
            add(p.eveningTime.label() + if (tonight) " tonight" else "")
        if (ReminderPlanner.enabled(p, date, ReminderKind.MORNING))
            add(p.morningTime.label() + if (tonight) " tomorrow" else "")
        if (ReminderPlanner.enabled(p, date, ReminderKind.BRING_IN))
            add(p.bringInTime.label() + if (tonight) " tomorrow" else "")
    }
    val label = when {
        !allowed -> "Notifications off"
        times.isEmpty() -> "Reminders off"
        tonight -> times.joinToString(" · ")
        else -> "Reminders on · " + times.joinToString(" and ")
    }
    Row(Modifier.fillMaxWidth().clickable(onClick = settings).heightIn(min = 48.dp),
        verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(9.dp)) {
        Icon(Icons.Outlined.Notifications, null, Modifier.size(20.dp))
        Text(label, color = MaterialTheme.colorScheme.onSurfaceVariant)
    }
}

@Composable
fun Today(profile: UserProfile, council: Council, now: ZonedDateTime, allowed: Boolean, edit: Edit,
          settings: () -> Unit, schedule: () -> Unit) {
    val days = ScheduleEngine.upcoming(profile.zone, now.toLocalDate(), 14).map { it.date }.distinct()
    val date = days.first()
    val bins = ScheduleEngine.bins(profile.zone, date)
    val out = profile.reminders.binsOutOn == date
    val copy = TodayCopy(now, date, bins, out)
    val muted = MaterialTheme.colorScheme.onSurfaceVariant
    Column(Modifier.fillMaxSize().verticalScroll(rememberScrollState()),
        horizontalAlignment = Alignment.CenterHorizontally) {
        Row(Modifier.fillMaxWidth().heightIn(min = 64.dp).padding(start = 24.dp, end = 12.dp),
            verticalAlignment = Alignment.CenterVertically) {
            Row(Modifier.weight(1f).clickable(onClick = settings).heightIn(min = 48.dp),
                verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                Icon(Icons.Outlined.LocationOn, null, Modifier.size(20.dp))
                Text(council.name, Modifier.weight(1f, fill = false), style = MaterialTheme.typography.titleMedium)
                Icon(Icons.Outlined.KeyboardArrowDown, null, Modifier.size(18.dp))
            }
            IconButton(settings) { Icon(Icons.Outlined.Settings, "Settings") }
        }
        Column(Modifier.fillMaxWidth().padding(start = 26.dp, top = 28.dp, end = 26.dp)) {
            Eyebrow(copy.eyebrow)
            Text(copy.verdict, Modifier.padding(vertical = 6.dp), fontSize = 53.sp, lineHeight = 57.sp,
                letterSpacing = (-2.5).sp, fontWeight = FontWeight.Medium)
            Text(copy.sentence, color = muted, fontSize = 19.sp, lineHeight = 24.sp)
        }
        Stage(bins, Modifier.widthIn(max = 440.dp).fillMaxWidth().aspectRatio(1.195f))
        FlowRow(Modifier.fillMaxWidth().padding(horizontal = 22.dp, vertical = 8.dp),
            horizontalArrangement = Arrangement.spacedBy(24.dp, Alignment.CenterHorizontally)) {
            bins.forEach {
                Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                    Lid(it)
                    Text(it.displayName, fontWeight = FontWeight.Medium)
                }
            }
        }
        Column(Modifier.fillMaxWidth().padding(horizontal = 26.dp, vertical = 12.dp)) {
            HorizontalDivider()
            val following = days[1]
            Row(Modifier.fillMaxWidth().clickable(onClick = schedule).padding(vertical = 14.dp),
                verticalAlignment = Alignment.CenterVertically) {
                Column(Modifier.weight(1f)) {
                    Text("Then ${TodayCopy.plainDate(following)}:", color = muted)
                    Text(TodayCopy.list(ScheduleEngine.bins(profile.zone, following)), fontWeight = FontWeight.SemiBold)
                }
                Icon(Icons.AutoMirrored.Outlined.KeyboardArrowRight, "Open schedule")
            }
            AlarmLine(profile.reminders, date, allowed, settings)
            if (copy.allowsKerb) TextButton({
                edit { it.copy(reminders = it.reminders.copy(binsOutOn = if (out) null else date)) }
            }) { Text(if (out) "Undo" else "They're out") }
        }
    }
}
