package nz.bindaynz.app

import android.content.Context
import androidx.compose.runtime.Composable
import androidx.compose.runtime.collectAsState
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import androidx.datastore.preferences.core.Preferences
import androidx.datastore.preferences.core.longPreferencesKey
import androidx.glance.*
import androidx.glance.action.actionStartActivity
import androidx.glance.action.clickable
import androidx.glance.appwidget.*
import androidx.glance.appwidget.state.updateAppWidgetState
import androidx.glance.layout.*
import androidx.glance.text.*
import androidx.glance.unit.ColorProvider
import java.time.format.DateTimeFormatter
import java.util.Locale
import nz.bindaynz.app.core.*
import nz.bindaynz.app.ui.prop

class TonightReceiver : GlanceAppWidgetReceiver() {
    override val glanceAppWidget = TonightWidget()
}
class NextReceiver : GlanceAppWidgetReceiver() {
    override val glanceAppWidget = NextWidget()
}

private val revision = longPreferencesKey("revision")

suspend fun refreshWidgets(context: Context) {
    val manager = GlanceAppWidgetManager(context)
    for (widget in listOf(TonightWidget(), NextWidget())) {
        for (id in manager.getGlanceIds(widget.javaClass)) {
            updateAppWidgetState(context, id) { it[revision] = System.currentTimeMillis() }
            widget.update(context, id)
        }
    }
}

class TonightWidget : BinWidget(false)
class NextWidget : BinWidget(true)

abstract class BinWidget(private val wide: Boolean) : GlanceAppWidget() {
    override val sizeMode = SizeMode.Exact
    override suspend fun provideGlance(context: Context, id: GlanceId) {
        val stream = ProfileStore.observe(context)
        val initial = ProfileStore.read(context)
        provideContent {
            // Observe the day tick even when a live session still has the same profile.
            val tick = currentState<Preferences>()[revision]
            val now = androidx.compose.runtime.remember(tick) { ProfileStore.now(context) }
            val profile = stream.collectAsState(initial).value
            val size = LocalSize.current
            val large = wide && size.width >= 210.dp
            val tall = size.height >= 145.dp
            Row(GlanceModifier.fillMaxSize().background(ImageProvider(R.drawable.widget_ground))
                .clickable(actionStartActivity<MainActivity>()).padding(if (tall) 15.dp else 9.dp),
                verticalAlignment = Alignment.CenterVertically) {
                if (profile == null) {
                    Text("Set up Bin Day NZ", style = heading)
                } else {
                    val dates = ScheduleEngine.upcoming(profile.zone, now.toLocalDate(), 14).map { it.date }.distinct()
                    val day = dates.first()
                    val bins = ScheduleEngine.bins(profile.zone, day)
                    val copy = TodayCopy(now, day, bins, profile.reminders.binsOutOn == day)
                    Column(GlanceModifier.defaultWeight().fillMaxHeight()) {
                        DayHeader(copy.widgetLabel.dateLine, copy.widgetLabel.headline)
                        if (large) {
                            Names(bins)
                        } else {
                            Row(GlanceModifier.fillMaxWidth().defaultWeight(),
                                horizontalAlignment = Alignment.CenterHorizontally) {
                                bins.forEach { bin ->
                                    Image(ImageProvider(bin.prop), bin.displayName,
                                        GlanceModifier.defaultWeight().fillMaxHeight(), contentScale = ContentScale.Fit)
                                }
                            }
                        }
                    }
                    if (large) {
                        Spacer(GlanceModifier.width(1.dp).fillMaxHeight().background(ColorProvider(R.color.muted)))
                        Spacer(GlanceModifier.width(12.dp))
                        Column(GlanceModifier.defaultWeight().fillMaxHeight()) {
                            val next = dates[1]
                            DayHeader(next.format(shortDay), if (ScheduleEngine.startOfWeek(next) ==
                                ScheduleEngine.startOfWeek(now.toLocalDate()).plusWeeks(1)) "Next week" else "Next")
                            Names(ScheduleEngine.bins(profile.zone, next))
                        }
                    }
                }
            }
        }
    }
}

private val heading = TextStyle(color = ColorProvider(R.color.ink), fontSize = 18.sp, fontWeight = FontWeight.Bold)
private val small = TextStyle(color = ColorProvider(R.color.muted), fontSize = 12.sp)
private val shortDay = DateTimeFormatter.ofPattern("EEE d MMM", Locale.ENGLISH)

@Composable
private fun DayHeader(dateLine: String, title: String) {
    Text(dateLine, style = small, maxLines = 2)
    Text(title, style = heading, maxLines = 2)
}

@Composable
private fun Names(bins: List<BinType>) {
    Spacer(GlanceModifier.height(6.dp))
    bins.forEach {
        Row(verticalAlignment = Alignment.CenterVertically) {
            Spacer(GlanceModifier.size(7.dp).background(androidx.compose.ui.graphics.Color(it.lidTone)))
            Spacer(GlanceModifier.width(6.dp))
            Text(it.displayName, style = small)
        }
    }
}
