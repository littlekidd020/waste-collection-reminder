package nz.bindaynz.app.ui

import android.Manifest
import android.app.AlarmManager
import android.app.TimePickerDialog
import android.content.ActivityNotFoundException
import android.net.Uri
import android.widget.Toast
import android.content.Intent
import android.os.Build
import android.provider.Settings as AndroidSettings
import androidx.activity.compose.BackHandler
import androidx.activity.compose.rememberLauncherForActivityResult
import androidx.activity.result.contract.ActivityResultContracts
import androidx.compose.foundation.*
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.items
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.automirrored.filled.ArrowBack
import androidx.compose.material.icons.outlined.Search
import androidx.compose.material3.*
import androidx.compose.runtime.*
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.ui.*
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.res.painterResource
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.unit.*
import androidx.lifecycle.compose.LifecycleResumeEffect
import java.time.*
import java.time.format.DateTimeFormatter
import java.util.Locale
import kotlinx.serialization.encodeToString
import kotlinx.serialization.json.Json
import nz.bindaynz.app.Edit
import nz.bindaynz.app.R
import nz.bindaynz.app.core.*

val Frequency.label get() = if (this == Frequency.WEEKLY) "Weekly" else "Fortnightly"
fun LocalTime.label() = format(DateTimeFormatter.ofPattern("h:mm a", Locale.ENGLISH)).lowercase(Locale.ENGLISH)

@Composable
private fun BackButton(onClick: () -> Unit) {
    IconButton(onClick) { Icon(Icons.AutoMirrored.Filled.ArrowBack, "Back") }
}

@Composable
fun Setup(existing: UserProfile?, today: LocalDate, cancel: () -> Unit, save: (UserProfile) -> Unit) {
    val start = if (existing == null) 0 else 1
    var step by rememberSaveable { mutableIntStateOf(start) }
    var councilId by rememberSaveable { mutableStateOf(existing?.councilId) }
    val council = CouncilDirectory.find(councilId)
    var encoded by rememberSaveable { mutableStateOf("[]") }
    val draft = remember(encoded) { Json.decodeFromString<List<CollectionSchedule>>(encoded) }
    fun change(list: List<CollectionSchedule>) {
        encoded = Json.encodeToString(list)
    }
    var optIn by rememberSaveable { mutableStateOf(true) }
    fun submit() {
        save(UserProfile(requireNotNull(councilId), CollectionZone(draft),
            ReminderPreferences(evening = optIn, morning = optIn)))
    }
    val permission = rememberLauncherForActivityResult(ActivityResultContracts.RequestPermission()) { step = 4 }
    fun back() { if (step == start) cancel() else step-- }
    BackHandler(step > start || existing != null) { back() }
    Column(Modifier.fillMaxSize().padding(horizontal = 24.dp)) {
        if (step > 0) BackButton(::back)
        if (step == 1) {
            Text("Find your council", style = MaterialTheme.typography.displaySmall)
            var query by rememberSaveable { mutableStateOf("") }
            OutlinedTextField(query, { query = it }, Modifier.fillMaxWidth().padding(vertical = 16.dp),
                singleLine = true, shape = MaterialTheme.shapes.extraLarge,
                leadingIcon = { Icon(Icons.Outlined.Search, null) }, label = { Text("Council, suburb or region") })
            val matches = remember(query) { CouncilDirectory.search(query) }
            if (matches.isEmpty()) Text("No council found. Try the region or council name.")
            LazyColumn {
                items(matches, key = { it.id }) { option ->
                    ListItem(headlineContent = { Text(option.name) }, supportingContent = { Text(option.region) },
                        modifier = Modifier.clickable {
                            if (option.id != councilId || encoded == "[]") {
                                change(existing?.takeIf { it.councilId == option.id }?.zone?.schedules.orEmpty())
                            }
                            councilId = option.id
                            step = 2
                        })
                }
            }
            return@Column
        }
        Column(Modifier.weight(1f).verticalScroll(rememberScrollState()),
            verticalArrangement = Arrangement.spacedBy(16.dp, Alignment.CenterVertically)) {
            when (step) {
                0 -> {
                    Text("Bin Day NZ", style = MaterialTheme.typography.displayLarge, letterSpacing = (-2).sp)
                    Text("Know which bins go out tonight. Get a reminder before collection day and check what goes where.",
                        style = MaterialTheme.typography.titleLarge)
                    Text("An independent app, not made by or affiliated with any council or government agency.",
                        style = MaterialTheme.typography.bodyMedium, color = MaterialTheme.colorScheme.onSurfaceVariant)
                    Image(painterResource(R.drawable.prop_trio), null, Modifier.fillMaxWidth().height(330.dp))
                }
                2 -> {
                    Text("Your collections", style = MaterialTheme.typography.headlineLarge)
                    Text("${council!!.name} · Choose each bin you use and enter its next confirmed date.")
                    GuideLink(sourceTitle("Check your collection dates", council.collectionDayUrl), council.collectionDayUrl)
                    for (bin in council.services.filterNot { it == BinType.INORGANIC }) {
                        val rule = draft.find { it.binType == bin }
                        val context = LocalContext.current
                        val next = rule?.let { ScheduleEngine.upcoming(CollectionZone(listOf(it)), today, 1).first().date }
                        fun set(value: CollectionSchedule?) =
                            change(draft.filterNot { it.binType == bin } + listOfNotNull(value))
                        fun pick() {
                            val d = next ?: today
                            android.app.DatePickerDialog(context, { _, y, m, day ->
                                set(CollectionSchedule(bin, rule?.frequency ?: Frequency.WEEKLY, LocalDate.of(y, m + 1, day)))
                            }, d.year, d.monthValue - 1, d.dayOfMonth).apply {
                                datePicker.minDate = today.atStartOfDay(ZoneId.systemDefault()).toInstant().toEpochMilli()
                                show()
                            }
                        }
                        ElevatedCard(Modifier.fillMaxWidth()) {
                            Column(Modifier.padding(16.dp)) {
                                Row(verticalAlignment = Alignment.CenterVertically) {
                                    Lid(bin)
                                    Text(bin.displayName, Modifier.weight(1f).padding(horizontal = 10.dp))
                                    Switch(rule != null, { if (it) pick() else set(null) },
                                        Modifier.semantics { contentDescription = bin.displayName })
                                }
                                if (rule != null && next != null) {
                                    Row(horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                                        Frequency.entries.forEach { freq ->
                                            FilterChip(rule.frequency == freq, { if (rule.frequency != freq) set(CollectionSchedule(bin, freq, next)) },
                                                { Text(freq.label) })
                                        }
                                    }
                                    TextButton({ pick() }) { Text("Next · ${TodayCopy.plainDate(next)} ${next.year}") }
                                }
                            }
                        }
                    }
                    if (BinType.INORGANIC in council.services) Text("Inorganic collection is booked separately.")
                    if (existing?.zone?.schedules?.any { it.changes.isNotEmpty() } == true)
                        Text("Changing a bin’s date or frequency resets its individual date changes.")
                }
                3 -> {
                    Text("A timely reminder", style = MaterialTheme.typography.displaySmall)
                    Text("Get a reminder at 7:00 pm the night before and 7:00 am on collection day. Change these times in Settings.")
                    OnTimeReminders()
                }
                4 -> {
                    Text("You’re all set", style = MaterialTheme.typography.displayMedium)
                    Text(council!!.name)
                    Stage(draft.map { it.binType }, Modifier.fillMaxWidth().height(280.dp))
                }
            }
        }
        if (step == 3) TextButton({ optIn = false; step = 4 }) { Text("Not now") }
        Button({
            when (step) {
                0 -> step = 1
                2 -> if (existing != null) submit() else step = 3
                3 -> {
                    optIn = true
                    if (Build.VERSION.SDK_INT >= 33) permission.launch(Manifest.permission.POST_NOTIFICATIONS)
                    else step = 4
                }
                4 -> submit()
            }
        }, Modifier.fillMaxWidth().padding(vertical = 16.dp).heightIn(min = 56.dp),
            enabled = step != 2 || draft.isNotEmpty()) {
            Text(when (step) {
                0 -> "Get started"
                2 -> if (existing == null) "Continue" else "Save schedule"
                3 -> "Allow notifications"
                else -> "See Today"
            })
        }
    }
}

@Composable
fun Settings(profile: UserProfile, council: Council, allowed: Boolean, edit: Edit, back: () -> Unit, setup: () -> Unit) {
    val context = LocalContext.current
    val prefs = profile.reminders
    fun update(change: (ReminderPreferences) -> ReminderPreferences) {
        edit { it.copy(reminders = change(it.reminders)) }
    }
    Column(Modifier.fillMaxSize().verticalScroll(rememberScrollState()).padding(horizontal = 24.dp),
        verticalArrangement = Arrangement.spacedBy(14.dp)) {
        BackButton(back)
        Text("Settings", style = MaterialTheme.typography.displaySmall)
        Text(council.name, style = MaterialTheme.typography.titleLarge)
        OutlinedButton(setup) { Text("Change council or schedule") }
        HorizontalDivider()
        Text("Reminders", style = MaterialTheme.typography.headlineSmall)
        if (!allowed) Button({
            context.startActivity(Intent(AndroidSettings.ACTION_APP_NOTIFICATION_SETTINGS)
                .putExtra(AndroidSettings.EXTRA_APP_PACKAGE, context.packageName))
        }) { Text("Enable notifications in Android settings") }
        TimeRow("Evening before", prefs.evening, prefs.eveningTime,
            { on -> update { it.copy(evening = on) } }, { time -> update { it.copy(eveningTime = time) } })
        TimeRow("Morning of", prefs.morning, prefs.morningTime,
            { on -> update { it.copy(morning = on) } }, { time -> update { it.copy(morningTime = time) } })
        TimeRow("Bring bins in", prefs.bringIn, prefs.bringInTime,
            { on -> update { it.copy(bringIn = on) } }, { time -> update { it.copy(bringInTime = time) } })
        OnTimeReminders(settings = true)
        HorizontalDivider()
        Text("Privacy", style = MaterialTheme.typography.headlineSmall)
        Text("Your schedule stays on this device. No accounts or analytics. Camera frames aren’t saved or uploaded. Links open in your browser.")
        GuideLink("Privacy policy", PRIVACY_POLICY_URL)
        HorizontalDivider()
        Text("About", style = MaterialTheme.typography.headlineSmall)
        Text(independentNote(council))
        GuideLink(sourceTitle(council.name, council.website), council.website)
        GuideLink("Official sources for all 67 councils", COUNCIL_SOURCES_URL)
        Licences()
        Spacer(Modifier.height(32.dp))
    }
}

/** The model behind Sort is under the MIT licence, which has to travel with it. */
@Composable
private fun Licences() {
    val assets = LocalContext.current.assets
    var open by remember { mutableStateOf(false) }
    TextButton({ open = !open }) { Text(if (open) "Hide licences" else "Licences for Sort’s recognition model") }
    if (open) listOf("TinyCLIP", "OpenAI-CLIP").forEach { name ->
        val text = remember(name) {
            assets.open("lens/LICENSE-$name.txt").bufferedReader().use { it.readText() }
        }
        Text(text, style = MaterialTheme.typography.bodySmall, color = MaterialTheme.colorScheme.onSurfaceVariant)
    }
}

@Composable
private fun OnTimeReminders(settings: Boolean = false) {
    val context = LocalContext.current
    if (Build.VERSION.SDK_INT < 31) {
        if (settings) Text("Times follow Auckland. Android schedules reminders approximately.")
        return
    }
    val alarms = context.getSystemService(AlarmManager::class.java)!!
    var exact by remember { mutableStateOf(alarms.canScheduleExactAlarms()) }
    LifecycleResumeEffect(alarms) {
        exact = alarms.canScheduleExactAlarms()
        onPauseOrDispose { }
    }
    if (settings) {
        Text(if (exact) "Times follow Auckland. On-time reminders are enabled."
             else "Times follow Auckland. Reminders may arrive late.")
    }
    if (exact) return

    Column(verticalArrangement = Arrangement.spacedBy(6.dp)) {
        if (settings) Text("On-time reminders", style = MaterialTheme.typography.titleMedium)
        Text("Allow alarms so your reminder can arrive at the time you choose, before the truck comes.")
        OutlinedButton({
            try {
                context.startActivity(Intent(AndroidSettings.ACTION_REQUEST_SCHEDULE_EXACT_ALARM,
                    Uri.fromParts("package", context.packageName, null)))
            } catch (_: ActivityNotFoundException) {
                Toast.makeText(context, "Open Alarms & reminders in Android settings.", Toast.LENGTH_LONG).show()
            }
        }) { Text(if (settings) "Open Alarms & reminders" else "Allow on-time reminders") }
    }
}

@Composable
private fun TimeRow(title: String, on: Boolean, time: LocalTime, toggle: (Boolean) -> Unit, set: (LocalTime) -> Unit) {
    val context = LocalContext.current
    Row(verticalAlignment = Alignment.CenterVertically) {
        Text(title, Modifier.weight(1f))
        TextButton({
            TimePickerDialog(context, { _, h, m -> set(LocalTime.of(h, m)) }, time.hour, time.minute, false).show()
        }) { Text(time.label()) }
        Switch(on, toggle, Modifier.semantics { contentDescription = title })
    }
}

private const val PRIVACY_POLICY_URL =
    "https://github.com/littlekidd020/waste-collection-reminder/blob/main/docs/privacy-policy.md"

internal const val COUNCIL_SOURCES_URL =
    "https://github.com/littlekidd020/waste-collection-reminder/blob/main/docs/council-sources.md"
