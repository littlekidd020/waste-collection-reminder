package nz.bindaynz.app

import android.app.NotificationManager
import android.os.Bundle
import android.widget.Toast
import androidx.activity.ComponentActivity
import androidx.activity.compose.setContent
import androidx.activity.enableEdgeToEdge
import androidx.compose.foundation.layout.*
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.outlined.*
import androidx.compose.material3.*
import androidx.compose.runtime.*
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.unit.dp
import androidx.lifecycle.compose.LifecycleResumeEffect
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import androidx.lifecycle.lifecycleScope
import androidx.navigation.compose.*
import java.io.IOException
import java.time.format.TextStyle
import java.util.Locale
import kotlinx.coroutines.delay
import kotlinx.coroutines.launch
import nz.bindaynz.app.core.*
import nz.bindaynz.app.reminders.Reminders
import nz.bindaynz.app.ui.*

typealias Edit = ((UserProfile) -> UserProfile) -> Unit

class MainActivity : ComponentActivity() {
    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        enableEdgeToEdge()
        lifecycleScope.launch {
            if (BuildConfig.DEBUG && savedInstanceState == null) {
                ProfileStore.prepareDebug(applicationContext, intent)
            }
            val initial = ProfileStore.read(applicationContext)
            val flow = ProfileStore.observe(applicationContext)
            setContent {
                val profile by flow.collectAsStateWithLifecycle(initial)
                // Returning from Alarms & reminders can change access during setup or in Settings.
                LifecycleResumeEffect(Unit) {
                    lifecycleScope.launch { Reminders.refresh(applicationContext) }
                    onPauseOrDispose { }
                }
                BinTheme {
                    Surface(Modifier.fillMaxSize()) {
                        val current = profile
                        if (current == null) {
                            Box(Modifier.safeDrawingPadding().imePadding()) {
                                Setup(null, ProfileStore.now(this@MainActivity).toLocalDate(), {}) {
                                    persist { ProfileStore.save(applicationContext, it) }
                                }
                            }
                        } else {
                            Home(current) { change -> persist { ProfileStore.update(applicationContext, change) } }
                        }
                    }
                }
            }
        }
    }

    private fun persist(write: suspend () -> Unit) {
        lifecycleScope.launch {
            try {
                write()
                Reminders.refresh(applicationContext)
            } catch (_: IOException) {
                Toast.makeText(applicationContext, "Couldn’t save. Check storage and try again.", Toast.LENGTH_LONG).show()
            }
        }
    }
}

private val tabs = listOf("Today" to Icons.Outlined.Home, "Schedule" to Icons.Outlined.CalendarMonth,
    "Sort" to Icons.Outlined.CenterFocusStrong, "Guide" to Icons.Outlined.MenuBook)

@Composable
private fun Home(profile: UserProfile, edit: Edit) {
    val context = LocalContext.current
    val nav = rememberNavController()
    val entry by nav.currentBackStackEntryAsState()
    val route = entry?.destination?.route
    val council = requireNotNull(CouncilDirectory.find(profile.councilId))
    var now by remember { mutableStateOf(ProfileStore.now(context)) }
    var allowed by remember { mutableStateOf(false) }
    LifecycleResumeEffect(Unit) {
        now = ProfileStore.now(context)
        allowed = context.getSystemService(NotificationManager::class.java)!!.areNotificationsEnabled()
        onPauseOrDispose { }
    }
    LaunchedEffect(Unit) {
        while (true) {
            delay(60_000L - System.currentTimeMillis() % 60_000L)
            now = ProfileStore.now(context)
        }
    }
    fun tab(name: String) {
        nav.navigate(name) {
            popUpTo("Today")
            launchSingleTop = true
        }
    }
    Scaffold(
        contentWindowInsets = WindowInsets.safeDrawing,
        bottomBar = {
            if (tabs.any { it.first == route }) {
                NavigationBar(containerColor = MaterialTheme.colorScheme.surfaceContainer) {
                    tabs.forEach { (name, icon) ->
                        NavigationBarItem(route == name, { tab(name) }, { Icon(icon, null) },
                            label = { Text(name) })
                    }
                }
            }
        }
    ) { padding ->
        NavHost(nav, "Today", Modifier.padding(padding).consumeWindowInsets(padding).imePadding()) {
            composable("Today") {
                Today(profile, council, now, allowed, edit,
                    { nav.navigate("Settings") }, { tab("Schedule") })
            }
            composable("Schedule") {
                Schedule(profile, council, now, allowed, edit) { nav.navigate("Settings") }
            }
            composable("Sort") { SortScreen(council) }
            composable("Guide") {
                GuideScreen(council) { bin ->
                    profile.zone.schedules.find { it.binType == bin }?.let {
                        val day = it.anchorDate.dayOfWeek.getDisplayName(TextStyle.FULL, Locale.ENGLISH)
                        "${it.frequency.label} · $day"
                    }
                }
            }
            composable("Settings") {
                Settings(profile, council, allowed, edit, { nav.popBackStack() }, { nav.navigate("Edit") })
            }
            composable("Edit") {
                Setup(profile, now.toLocalDate(), { nav.popBackStack() }) { changed ->
                    edit { changed.copy(reminders = it.reminders.copy(binsOutOn = null)) }
                    nav.popBackStack()
                }
            }
        }
    }
}
