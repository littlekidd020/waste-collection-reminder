package nz.bindaynz.app.reminders

import android.Manifest
import android.app.*
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.net.Uri
import android.os.Build
import java.time.LocalDate
import java.time.ZonedDateTime
import java.util.concurrent.TimeUnit
import kotlinx.coroutines.*
import kotlinx.coroutines.sync.Mutex
import kotlinx.coroutines.sync.withLock
import nz.bindaynz.app.MainActivity
import nz.bindaynz.app.ProfileStore
import nz.bindaynz.app.R
import nz.bindaynz.app.core.*
import nz.bindaynz.app.refreshWidgets

private const val CHANNEL = "binday.collection"
private const val DONE = "binday.done"
private const val SNOOZE = "binday.snooze"
private const val WAKE = "binday.wake"
private const val MIDNIGHT = "binday.midnight"
private const val FLAGS = PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT
private val hour = TimeUnit.HOURS.toMillis(1)

class ReminderReceiver : BroadcastReceiver() {
    override fun onReceive(context: Context, intent: Intent) {
        val result = goAsync()
        CoroutineScope(Dispatchers.IO).launch {
            try {
                Reminders.refresh(context, intent)
            } finally {
                result.finish()
            }
        }
    }
}

private data class Alert(val date: LocalDate, val kind: ReminderKind, val snoozed: Boolean = false) {
    val id get() = ReminderPlanner.identifier(date, kind)
    val key get() = if (snoozed) ReminderPlanner.snoozeIdentifier(id) else id

    fun active(profile: UserProfile) = ReminderPlanner.enabled(profile.reminders, date, kind) &&
        ScheduleEngine.bins(profile.zone, date).isNotEmpty()

    companion object {
        fun parse(key: String): Alert? {
            val parts = key.split('.')
            if (parts.size < 3 || parts[0] != "binday") return null
            val stamp = parts[1].toLongOrNull() ?: return null
            val kind = ReminderKind.entries.find { it.suffix == parts[2] } ?: return null
            val date = java.time.Instant.ofEpochSecond(stamp).atZone(ScheduleEngine.zoneId).toLocalDate()
            return Alert(date, kind, key.endsWith(".snooze"))
        }
    }
}

object Reminders {
    private val mutex = Mutex()

    suspend fun refresh(context: Context, intent: Intent? = null) = withContext(Dispatchers.IO) {
        mutex.withLock {
            val now = ProfileStore.now(context)
            val notifications = context.getSystemService(NotificationManager::class.java)!!
            val action = intent?.data?.schemeSpecificPart?.let { Alert.parse(it) }
            if (action != null) {
                notifications.cancel(action.id, 0)
                if (intent?.action == DONE && action.kind != ReminderKind.BRING_IN &&
                    action.date >= now.toLocalDate()
                ) {
                    ProfileStore.update(context) { profile ->
                        if (action.active(profile)) profile.copy(
                            reminders = profile.reminders.copy(binsOutOn = action.date)
                        ) else profile
                    }
                }
            }
            val profile = ProfileStore.read(context)
            // Only cache pending fire times. All content is derived from the latest DataStore profile.
            val cache = context.getSharedPreferences("alarms", Context.MODE_PRIVATE)
            if (profile != null && !ProfileStore.frozen(context)) {
                notifications.createNotificationChannel(
                    NotificationChannel(CHANNEL, "Collection reminders", NotificationManager.IMPORTANCE_HIGH)
                )
                notifications.activeNotifications.forEach { posted ->
                    val previous = posted.tag?.let { Alert.parse(it) } ?: return@forEach
                    if (!previous.active(profile) || previous.date < now.toLocalDate()) {
                        notifications.cancel(previous.id, 0)
                    }
                }
                val pending = mutableMapOf<String, Long>()
                val millis = now.toInstant().toEpochMilli()
                // An inexact alarm can arrive late, including across midnight. Process all
                // outstanding deliveries together before replacing the batch.
                for ((key, time) in cache.all) {
                    val alert = Alert.parse(key) ?: continue
                    if (time !is Long || !alert.active(profile)) continue
                    if (time <= millis && millis - time < 3 * hour) {
                        post(context, notifications, profile, alert)
                    } else if (alert.snoozed && time > millis) {
                        pending[key] = time
                    }
                }
                if (action != null && intent?.action == SNOOZE && action.active(profile)) {
                    pending[action.copy(snoozed = true).key] = millis + hour
                }
                for (reminder in ReminderPlanner.plan(profile.zone, profile.reminders, now)) {
                    pending[reminder.id] = reminder.date.toInstant().toEpochMilli()
                }
                val editor = cache.edit().clear()
                pending.forEach { (key, time) -> editor.putLong(key, time) }
                editor.apply()
                scheduleWake(context, now, pending.values.minOrNull())
            } else {
                cache.edit().clear().apply()
                notifications.cancelAll()
                val alarms = context.getSystemService(AlarmManager::class.java)!!
                alarms.cancel(wakeIntent(context, MIDNIGHT))
                alarms.cancel(wakeIntent(context, WAKE))
            }
            refreshWidgets(context)
        }
    }

    private fun wakeIntent(context: Context, action: String): PendingIntent = PendingIntent.getBroadcast(
        context, 0, Intent(context, ReminderReceiver::class.java).setAction(action), FLAGS
    )

    // Keep the day change independent so revoking exact-alarm access cannot
    // cancel widget refreshes. Every wake also replenishes the reminder batch.
    private fun scheduleWake(context: Context, now: ZonedDateTime, next: Long?) {
        val midnight = now.toLocalDate().plusDays(1).atStartOfDay(ScheduleEngine.zoneId)
        val alarms = context.getSystemService(AlarmManager::class.java)!!
        alarms.setAndAllowWhileIdle(
            AlarmManager.RTC_WAKEUP, midnight.toInstant().toEpochMilli(), wakeIntent(context, MIDNIGHT)
        )
        val wake = wakeIntent(context, WAKE)
        if (next == null) {
            alarms.cancel(wake)
            return
        }
        if (Build.VERSION.SDK_INT >= 31 && alarms.canScheduleExactAlarms()) {
            try {
                alarms.setExactAndAllowWhileIdle(AlarmManager.RTC_WAKEUP, next, wake)
                return
            } catch (_: SecurityException) {
                // Access can be withdrawn between the eligibility check and setExact.
            }
        }
        alarms.setAndAllowWhileIdle(AlarmManager.RTC_WAKEUP, next, wake)
    }

    private fun post(context: Context, manager: NotificationManager, profile: UserProfile, alert: Alert) {
        if (Build.VERSION.SDK_INT >= 33 &&
            context.checkSelfPermission(Manifest.permission.POST_NOTIFICATIONS) != PackageManager.PERMISSION_GRANTED
        ) return
        if (!manager.areNotificationsEnabled()) return
        val bins = ScheduleEngine.bins(profile.zone, alert.date)
        val open = PendingIntent.getActivity(
            context, 0, Intent(context, MainActivity::class.java)
                .addFlags(Intent.FLAG_ACTIVITY_CLEAR_TOP or Intent.FLAG_ACTIVITY_SINGLE_TOP), FLAGS
        )
        fun action(name: String, label: String): Notification.Action {
            val intent = Intent(context, ReminderReceiver::class.java).setAction(name)
                .setData(Uri.fromParts("binday", alert.key, null))
            return Notification.Action.Builder(
                null, label, PendingIntent.getBroadcast(context, 0, intent, FLAGS)
            ).build()
        }
        val notification = Notification.Builder(context, CHANNEL)
            .setSmallIcon(R.drawable.ic_notification)
            .setContentTitle(alert.kind.title)
            .setContentText(bins.joinToString("  ") { "${it.icon} ${it.displayName}" })
            .setCategory(Notification.CATEGORY_REMINDER)
            .setContentIntent(open)
            .setAutoCancel(true)
        if (alert.kind != ReminderKind.BRING_IN) notification.addAction(action(DONE, "They're out"))
        notification.addAction(action(SNOOZE, "Snooze"))
        manager.notify(alert.id, 0, notification.build())
    }
}
