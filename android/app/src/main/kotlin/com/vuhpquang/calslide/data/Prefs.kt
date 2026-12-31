package com.vuhpquang.calslide.data

import android.content.Context
import android.content.SharedPreferences
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.setValue
import com.vuhpquang.calslide.core.AccentChoice
import com.vuhpquang.calslide.core.Highlight
import com.vuhpquang.calslide.core.Highlights
import com.vuhpquang.calslide.core.HourRange
import com.vuhpquang.calslide.core.TodayStyle
import com.vuhpquang.calslide.core.WorkingTime
import java.time.DayOfWeek
import java.time.LocalDate
import kotlin.properties.ReadWriteProperty
import kotlin.reflect.KProperty

enum class Appearance(val label: String) { System("System"), Light("Light"), Dark("Dark") }

/** The three ways to look at the days. */
enum class MainView(val label: String) { Days("Days"), Hours("Hours"), Month("Month") }

enum class LaunchView(val label: String) { LeftOff("Where I left off"), Today("Today") }

/** Where the timeline was. Days are dates, so a time-zone change can't move them. */
data class SavedView(val start: LocalDate, val openDay: LocalDate?, val openWasToday: Boolean, val savedOn: LocalDate)

/** Every setting, readable from Compose and written through. Keys and stored values are a file format: never rename. */
class Prefs(context: Context) {
    private val store: SharedPreferences = context.getSharedPreferences("calslide", Context.MODE_PRIVATE)

    var appearance by enum("appearance", Appearance.System)
    var accent: AccentChoice by Stored(AccentChoice.parse(store.getString("accent", null))) { putString("accent", it.raw) }
    /** The owner's own colour, kept while another accent is in use. */
    var customAccent: AccentChoice.Custom? by Stored(AccentChoice.parse(store.getString("customAccent", null)) as? AccentChoice.Custom) {
        putString("customAccent", it?.raw)
    }
    var launchView by enum("launchView", LaunchView.LeftOff)
    var timeSlots by flag("timeSlots", false)
        private set
    private var monthView by flag("monthView", false)
    /** The month grid keeps what the days had: hours or none. */
    var mainView: MainView
        get() = if (monthView) MainView.Month else if (timeSlots) MainView.Hours else MainView.Days
        set(v) {
            monthView = v == MainView.Month
            if (v != MainView.Month) timeSlots = v == MainView.Hours
        }
    var yearBand by flag("yearBand", true)
    var todayBorder by flag("today.border", true)
    var todayBackground by flag("today.background", true)
    var todayBadge by flag("today.badge", true)
    val todayStyle: TodayStyle get() = TodayStyle(todayBorder, todayBackground, todayBadge)
    var shadeDaysOff by flag("shadeDaysOff", true)
    var shadeOffHours by flag("shadeOffHours", true)
    var autoCheck by flag("updates.autoCheck", true)
    var shareUsage by flag("shareUsage", true)

    /** Days the owner marked, in the Mac's own JSON. Oldest first: the last one made gives the tint. */
    var highlights: List<Highlight> by Stored(store.getString("highlights", null)?.let(Highlights::decode).orEmpty()) {
        putString("highlights", Highlights.encode(it))
    }

    /** The day's summary stands beside the days, in windows with the room for it. */
    var summaryColumn by flag("summaryColumn", false)

    private var sidebarState by mutableStateOf(if (store.contains("sidebar")) store.getBoolean("sidebar", false) else null)
    /** Calendars beside the timeline: what the owner picked, null until they do. */
    var sidebar: Boolean?
        get() = sidebarState
        set(v) {
            sidebarState = v
            store.edit().apply { if (v == null) remove("sidebar") else putBoolean("sidebar", v) }.apply()
        }

    private var hoursState by mutableStateOf(HourRange.sanitized(store.getInt("hourStart", 0), store.getInt("hourEnd", 24)))
    var hours: HourRange
        get() = hoursState
        set(v) {
            hoursState = v
            store.edit().putInt("hourStart", v.start).putInt("hourEnd", v.end).apply()
        }

    private var workingState by mutableStateOf(loadWorkingTime())
    var workingTime: WorkingTime
        get() = workingState
        set(v) {
            workingState = v
            store.edit().putStringSet("workDays", v.days.map { it.name }.toSet())
                .putInt("workStart", v.start).putInt("workEnd", v.end).apply()
        }

    /** Calendar id → shown, only for calendars the user has switched; the rest follow Android's own visibility. */
    private var choicesState by mutableStateOf(loadChoices())
    var calendarChoices: Map<Long, Boolean>
        get() = choicesState
        set(v) {
            choicesState = v
            store.edit().putStringSet("calendars", v.map { "${it.key}=${it.value}" }.toSet()).apply()
        }

    /** Zoom is remembered per screen size: a folded phone and its inner screen want different spans. */
    fun spanDays(wide: Boolean): Double? = store.getFloat(spanKey(wide), 0f).toDouble().takeIf { it > 0 }
    fun saveSpanDays(wide: Boolean, days: Double) = store.edit().putFloat(spanKey(wide), days.toFloat()).apply()
    private fun spanKey(wide: Boolean) = if (wide) "spanDays.wide" else "spanDays.compact"

    var view: SavedView?
        get() {
            val start = date("view.start") ?: return null
            return SavedView(start, date("view.openDay"), store.getBoolean("view.openWasToday", false), date("view.savedOn") ?: start)
        }
        set(v) = store.edit().putString("view.start", v?.start?.toString()).putString("view.openDay", v?.openDay?.toString())
            .putBoolean("view.openWasToday", v?.openWasToday == true).putString("view.savedOn", v?.savedOn?.toString()).apply()

    var askedForAccess by flag("askedForAccess", false)
    var lastUpdateCheck: Long
        get() = store.getLong("updates.lastCheck", 0)
        set(v) = store.edit().putLong("updates.lastCheck", v).apply()
    var lastSeenVersion: String?
        get() = store.getString("lastSeenVersion", null)
        set(v) = store.edit().putString("lastSeenVersion", v).apply()

    private fun date(key: String): LocalDate? = store.getString(key, null)?.let { runCatching { LocalDate.parse(it) }.getOrNull() }

    private fun loadWorkingTime(): WorkingTime {
        val days = store.getStringSet("workDays", null)
            ?.mapNotNull { n -> DayOfWeek.entries.firstOrNull { it.name == n } }?.toSet() ?: WorkingTime.STANDARD.days
        return WorkingTime.sanitized(days, store.getInt("workStart", 540), store.getInt("workEnd", 1080))
    }

    private fun loadChoices(): Map<Long, Boolean> = store.getStringSet("calendars", emptySet()).orEmpty().mapNotNull {
        val (id, shown) = it.split('=').takeIf { p -> p.size == 2 } ?: return@mapNotNull null
        (id.toLongOrNull() ?: return@mapNotNull null) to shown.toBoolean()
    }.toMap()

    private fun flag(key: String, default: Boolean) = Stored(store.getBoolean(key, default)) { putBoolean(key, it) }

    private inline fun <reified E : Enum<E>> enum(key: String, default: E) =
        Stored(enumValues<E>().firstOrNull { it.name == store.getString(key, null) } ?: default) { putString(key, it.name) }

    private inner class Stored<T>(initial: T, private val write: SharedPreferences.Editor.(T) -> Unit) : ReadWriteProperty<Any?, T> {
        private var state by mutableStateOf(initial)
        override fun getValue(thisRef: Any?, property: KProperty<*>): T = state
        override fun setValue(thisRef: Any?, property: KProperty<*>, value: T) {
            state = value
            store.edit().apply { write(value) }.apply()
        }
    }
}
