package com.vuhpquang.calslide.usage

import android.content.Context
import android.content.pm.ApplicationInfo
import android.os.Build
import com.vuhpquang.calslide.BuildConfig
import com.vuhpquang.calslide.data.Prefs
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.delay
import kotlinx.coroutines.launch
import java.io.File
import java.net.HttpURLConnection
import java.net.URL
import java.util.Locale
import java.util.TimeZone
import java.util.UUID
import kotlin.math.roundToInt

/** The `feature` ids CalSlide reports (the Mac's names where they mean the same). Add, never rename. */
enum class Feature(val id: String) {
    DayOpened("day_opened"),
    Navigation("page_navigation"),
    Zoom("zoom"),
    Today("today"),
    YearBand("year_band"),
    TimeSlots("time_slots"),
    CalendarFilter("calendar_filter"),
    EventDetails("event_details"),
    Settings("settings"),
    PenHover("pen_hover"),
    Shortcuts("keyboard_shortcuts"),
    DaySummary("day_summary"),
    HighlightEditor("highlight_editor"),
    ViewDays("view_timeline"),
    ViewMonth("view_tiles"),
    Widget("widget"),
}

/** Same id at most once per ten minutes, so sliding all day is still one event per window. */
class FeatureThrottle {
    private val last = HashMap<Feature, Long>()

    fun allows(feature: Feature, now: Long): Boolean {
        val before = last[feature]
        if (before != null && now - before < WINDOW) return false
        last[feature] = now
        return true
    }

    private companion object {
        const val WINDOW = 10 * 60_000L
    }
}

/**
 * Anonymous usage to Pulse (Settings → Updates → "Share anonymous usage data", on by default): app launches,
 * updates and which features are opened. Never calendar content. Debug builds send nothing.
 */
class Usage(private val context: Context, private val prefs: Prefs, private val scope: CoroutineScope) {
    private val store = FileStore(context)
    private val throttle = FeatureThrottle()
    private val debug = context.applicationInfo.flags and ApplicationInfo.FLAG_DEBUGGABLE != 0
    private val client = PulseClient(
        store = store, client = ::info, send = ::post, enabled = { prefs.shareUsage }, canSend = { !debug },
    )

    private var started = false

    /** Once the app is on screen. The widget runs this process too, and that is no launch. */
    fun start() {
        if (started) return
        started = true
        scope.launch(Dispatchers.IO) {
            pulseVersionChange(store.lastVersion, BuildConfig.VERSION_NAME)?.let { (from, to) ->
                client.track("app_updated", mapOf("from" to from, "to" to to))
            }
            store.lastVersion = BuildConfig.VERSION_NAME
            client.track("app_launched")
            delay(10_000)
            while (true) {
                client.flush()
                delay(60 * 60_000L)
            }
        }
    }

    fun opened(feature: Feature) {
        if (!prefs.shareUsage || !throttle.allows(feature, System.currentTimeMillis())) return
        scope.launch(Dispatchers.IO) { client.track("feature_opened", mapOf("feature" to feature.id)) }
    }

    fun onBackground() {
        scope.launch(Dispatchers.IO) { client.flush() }
    }

    fun setEnabled(on: Boolean) {
        prefs.shareUsage = on
        if (!on) scope.launch(Dispatchers.IO) { client.clear() }
    }

    private fun info(): PulseClientInfo {
        val dm = context.resources.displayMetrics
        return PulseClientInfo(
            id = store.installId, version = BuildConfig.VERSION_NAME, build = BuildConfig.VERSION_CODE.toString(),
            osVersion = Build.VERSION.RELEASE.orEmpty(), model = Build.MODEL.orEmpty(), arch = Build.SUPPORTED_ABIS.firstOrNull(),
            locale = Locale.getDefault().toString(), tz = TimeZone.getDefault().id,
            screen = "${(dm.widthPixels / dm.density).roundToInt()}x${(dm.heightPixels / dm.density).roundToInt()}",
        )
    }

    private fun post(body: String): Int? = try {
        val c = URL(PULSE_URL).openConnection() as HttpURLConnection
        try {
            c.requestMethod = "POST"
            c.doOutput = true
            c.connectTimeout = 15_000
            c.readTimeout = 15_000
            c.setRequestProperty("Content-Type", "application/json")
            c.outputStream.use { it.write(body.toByteArray()) }
            c.responseCode
        } finally {
            c.disconnect()
        }
    } catch (e: java.io.IOException) {
        null
    }

    /** Queue in `files/pulse/queue.jsonl`, bookkeeping in its own prefs (kept out of backups). */
    private class FileStore(context: Context) : PulseStore {
        private val file = File(context.filesDir, "pulse/queue.jsonl")
        private val prefs = context.getSharedPreferences("calslide.pulse", Context.MODE_PRIVATE)

        val installId: String
            get() = prefs.getString("installId", null) ?: UUID.randomUUID().toString().also { prefs.edit().putString("installId", it).apply() }
        var lastVersion: String?
            get() = prefs.getString("lastVersion", null)
            set(v) = prefs.edit().putString("lastVersion", v).apply()

        override fun readQueue(): List<String> =
            runCatching { if (file.exists()) file.readLines().filter { it.isNotBlank() } else emptyList() }.getOrDefault(emptyList())

        override fun writeQueue(lines: List<String>) {
            runCatching {
                if (lines.isEmpty()) file.delete() else {
                    file.parentFile?.mkdirs()
                    file.writeText(lines.joinToString("\n", postfix = "\n"))
                }
            }
        }

        override var dayCount: PulseDayCount?
            get() = prefs.getString("capDay", null)?.let { PulseDayCount(it, prefs.getInt("capCount", 0)) }
            set(v) = prefs.edit().putString("capDay", v?.day).putInt("capCount", v?.count ?: 0).apply()
        override var backoffMs: Long
            get() = prefs.getLong("backoffMs", 0)
            set(v) = prefs.edit().putLong("backoffMs", v).apply()
        override var retryAt: Long
            get() = prefs.getLong("retryAt", 0)
            set(v) = prefs.edit().putLong("retryAt", v).apply()
    }
}
