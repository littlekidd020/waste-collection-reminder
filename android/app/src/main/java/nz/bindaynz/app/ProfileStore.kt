package nz.bindaynz.app

import android.content.Context
import android.content.Intent
import androidx.datastore.preferences.core.edit
import androidx.datastore.preferences.core.stringPreferencesKey
import androidx.datastore.preferences.preferencesDataStore
import java.time.*
import kotlinx.coroutines.flow.*
import kotlinx.serialization.encodeToString
import kotlinx.serialization.json.Json
import nz.bindaynz.app.core.*

private val Context.profiles by preferencesDataStore("profiles")

object ProfileStore {
    private val json = Json { ignoreUnknownKeys = true }
    private fun debug(context: Context) = context.getSharedPreferences("screenshots", Context.MODE_PRIVATE)
    private fun key(context: Context) = stringPreferencesKey(
        if (BuildConfig.DEBUG && debug(context).getBoolean("sample", false)) "sample" else "profile"
    )

    fun observe(context: Context): Flow<UserProfile?> = context.profiles.data.map { prefs ->
        prefs[key(context)]?.let { json.decodeFromString<UserProfile>(it) }
    }

    suspend fun read(context: Context) = observe(context).first()

    suspend fun save(context: Context, profile: UserProfile) {
        require(profile.zone.isValid)
        context.profiles.edit { it[key(context)] = json.encodeToString(profile) }
    }

    suspend fun update(context: Context, change: (UserProfile) -> UserProfile) {
        context.profiles.edit { prefs ->
            val key = key(context)
            val current = prefs[key] ?: return@edit
            val changed = change(json.decodeFromString(current))
            require(changed.zone.isValid)
            prefs[key] = json.encodeToString(changed)
        }
    }

    fun frozen(context: Context) = BuildConfig.DEBUG && debug(context).contains("now")

    fun now(context: Context): ZonedDateTime {
        if (frozen(context)) debug(context).getString("now", null)?.let {
            return LocalDateTime.parse(it).atZone(ScheduleEngine.zoneId)
        }
        return ZonedDateTime.now(ScheduleEngine.zoneId)
    }

    suspend fun prepareDebug(context: Context, intent: Intent) {
        if (!BuildConfig.DEBUG) return
        val seed = intent.getBooleanExtra("seedSample", false)
        val editor = debug(context).edit()
        if (intent.hasExtra("seedSample")) editor.putBoolean("sample", seed).remove("now")
        if (intent.hasExtra("now")) {
            val date = runCatching { LocalDateTime.parse(intent.getStringExtra("now")) }.getOrNull()
            editor.putString("now", date?.toString())
        }
        editor.apply()
        if (seed) {
            val first = LocalDate.of(2026, 12, 15)
            save(context, UserProfile(CouncilDirectory.auckland.id, CollectionZone(listOf(
                CollectionSchedule(BinType.RUBBISH, Frequency.WEEKLY, first.minusWeeks(2)),
                CollectionSchedule(BinType.RECYCLING, Frequency.FORTNIGHTLY, first.minusWeeks(2)),
                CollectionSchedule(BinType.FOOD_SCRAPS, Frequency.FORTNIGHTLY, first.minusWeeks(1))
            ))))
        }
    }
}
