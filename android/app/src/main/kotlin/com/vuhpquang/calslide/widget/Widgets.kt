package com.vuhpquang.calslide.widget

import android.app.AlarmManager
import android.app.PendingIntent
import android.app.job.JobInfo
import android.app.job.JobParameters
import android.app.job.JobScheduler
import android.app.job.JobService
import android.appwidget.AppWidgetManager
import android.content.ComponentName
import android.content.Context
import android.content.Intent
import android.content.res.ColorStateList
import android.graphics.Bitmap
import android.graphics.drawable.Icon
import android.net.Uri
import android.text.format.DateFormat
import android.util.Log
import android.util.SizeF
import android.util.TypedValue
import android.view.View
import android.widget.RemoteViews
import com.vuhpquang.calslide.CalSlideApplication
import com.vuhpquang.calslide.MainActivity
import com.vuhpquang.calslide.R
import com.vuhpquang.calslide.core.HighlightIndex
import com.vuhpquang.calslide.core.SpanTitle
import com.vuhpquang.calslide.core.TimeSpan
import com.vuhpquang.calslide.core.TimeText
import com.vuhpquang.calslide.core.WidgetDays
import com.vuhpquang.calslide.core.WidgetList
import com.vuhpquang.calslide.core.WidgetSize
import com.vuhpquang.calslide.data.Appearance
import com.vuhpquang.calslide.ui.theme.Palette
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.launch
import kotlinx.coroutines.sync.Mutex
import kotlinx.coroutines.sync.withLock
import java.time.LocalDate
import java.time.format.DateTimeFormatter
import kotlin.math.min
import kotlin.math.sqrt

/** The widgets on the home screen: what each one has open, drawing them, and when to draw them again. */
class Widgets(private val app: CalSlideApplication) {
    private val states = app.getSharedPreferences("calslide.widget", Context.MODE_PRIVATE)
    private val component = ComponentName(app, DaysWidget::class.java)
    private val lock = Mutex()

    /** Reads the calendars again and redraws, off the main thread. Nothing happens while there is no widget. */
    fun refresh(then: () -> Unit = {}) {
        app.scope.launch(Dispatchers.IO) {
            try {
                lock.withLock { draw() }
            } catch (e: RuntimeException) {
                // Calendar access withdrawn while reading, or a provider that is restarting: the last picture stays.
                Log.w("CalSlide", "widget not redrawn", e)
            } finally {
                then()
            }
        }
    }

    fun change(id: Int, edit: (WidgetDays, today: Int) -> WidgetDays) {
        val today = today()
        states.edit().putString("$id", edit(WidgetDays.restored(states.getString("$id", null), today), today).stored(today)).apply()
    }

    fun forget(ids: IntArray) = states.edit().apply { ids.forEach { remove("$it") } }.apply()

    private fun today() = app.store.data.value.indexer.index(LocalDate.now())

    private fun draw() {
        val manager = AppWidgetManager.getInstance(app) ?: return
        val ids = manager.getAppWidgetIds(component)
        if (ids.isEmpty()) return stopWatching()
        val today = today()
        val looks = looks()
        val contents = HashMap<IntRange, WidgetContent>()
        fun content(days: IntRange) = contents.getOrPut(days) {
            val data = app.store.peek(days)
            WidgetContent(data, HighlightIndex(app.prefs.highlights, data.indexer), today, System.currentTimeMillis(), app.prefs.workingTime, app.prefs.shadeDaysOff, app.prefs.todayStyle)
        }
        for (id in ids) {
            if (!app.provider.granted) {
                manager.updateAppWidget(id, base(looks, null).apply {
                    setOnClickPendingIntent(android.R.id.background, openApp(null))
                })
                continue
            }
            val state = WidgetDays.restored(states.getString("$id", null), today)
            val sizes = sizes(manager, id)
            // Every size in both appearances goes into one parcel: the pictures share what Android allows for them.
            val metrics = app.resources.displayMetrics
            val pixels = sizes.sumOf { (it.width * it.height).toDouble() } * metrics.density * metrics.density * looks.distinct().size
            val budget = metrics.widthPixels.toDouble() * metrics.heightPixels
            val density = metrics.density * min(1.0, sqrt(budget / pixels)).toFloat()
            val views = sizes.associateWith { size ->
                val kind = WidgetSize.of(size.width, size.height)
                val days = if (kind == WidgetSize.Full) state else state.reaching(today)
                views(id, size, kind, days, looks, density, content(if (kind == WidgetSize.Day) today..today else days.range))
            }
            manager.updateAppWidget(id, if (views.size == 1) views.values.first() else RemoteViews(views))
        }
        watch(if (app.provider.granted) content(today..today) else null)
    }

    /** The sizes the launcher may show it at (upright and on its side), in dp. */
    private fun sizes(manager: AppWidgetManager, id: Int): List<SizeF> {
        val options = manager.getAppWidgetOptions(id)
        val given = options.getParcelableArrayList(AppWidgetManager.OPTION_APPWIDGET_SIZES, SizeF::class.java).orEmpty()
        return given.filter { it.width > 0 && it.height > 0 }.distinct().take(4).ifEmpty {
            val w = options.getInt(AppWidgetManager.OPTION_APPWIDGET_MIN_WIDTH)
            val h = options.getInt(AppWidgetManager.OPTION_APPWIDGET_MAX_HEIGHT)
            listOf(if (w > 0 && h > 0) SizeF(w.toFloat(), h.toFloat()) else SizeF(360f, 184f))
        }
    }

    // MARK: one widget

    /** The palettes for light and for dark: the same one twice when the app is set to one of them. */
    private fun looks(): List<Palette> {
        fun of(dark: Boolean) = Palette.of(dark, app.prefs.accent, app.getColor(if (dark) android.R.color.system_accent1_200 else android.R.color.system_accent1_600))
        return when (app.prefs.appearance) {
            Appearance.System -> listOf(of(false), of(true))
            Appearance.Light -> of(false).let { listOf(it, it) }
            Appearance.Dark -> of(true).let { listOf(it, it) }
        }
    }

    /** The parts [kind] has; null is the message alone. A launcher puts the next views on top of the last ones, so each part is set both ways. */
    private fun base(looks: List<Palette>, kind: WidgetSize?) = RemoteViews(app.packageName, R.layout.widget_days).apply {
        fun show(part: Int, shown: Boolean) = setViewVisibility(part, if (shown) View.VISIBLE else View.GONE)
        show(R.id.head, kind == WidgetSize.Full)
        show(R.id.gap, kind != WidgetSize.Full)
        show(R.id.strip, kind != null)
        show(R.id.message, kind == null)
        val (light, dark) = looks
        setColorStateList(
            android.R.id.background, "setBackgroundTintList",
            ColorStateList.valueOf(light.canvas), ColorStateList.valueOf(dark.canvas),
        )
        for (id in listOf(R.id.title, R.id.message)) setColorInt(id, "setTextColor", light.text, dark.text)
        for (id in listOf(R.id.earlier, R.id.today, R.id.later)) setColorInt(id, "setColorFilter", light.secondary, dark.secondary)
    }

    private fun views(id: Int, size: SizeF, kind: WidgetSize, days: WidgetDays, looks: List<Palette>, density: Float, content: WidgetContent): RemoteViews = base(looks, kind).apply {
        val indexer = content.data.indexer
        val locale = app.resources.configuration.locales[0]
        val width = size.width - 2 * PADDING
        val height = size.height - PADDING - if (kind == WidgetSize.Full) HEAD else PADDING
        val drawn = HashMap<Palette, Bitmap>()
        fun picture(palette: Palette): Icon = Icon.createWithBitmap(drawn.getOrPut(palette) {
            val painter = WidgetPainter(density, app.resources.configuration.fontScale, palette, locale, DateFormat.is24HourFormat(app), content)
            if (kind == WidgetSize.Day) painter.day(width, height) else painter.strip(days, width, height, full = kind == WidgetSize.Full)
        })
        setIcon(R.id.picture, "setImageIcon", picture(looks[0]), picture(looks[1]))
        if (kind == WidgetSize.Full) {
            setTextViewText(R.id.title, SpanTitle.make(TimeSpan(days.first.toDouble(), WidgetDays.COUNT.toDouble()), indexer, locale))
            setOnClickPendingIntent(R.id.earlier, send(id, DaysWidget.PAGE, -1))
            setOnClickPendingIntent(R.id.today, send(id, DaysWidget.TODAY, 0))
            setOnClickPendingIntent(R.id.later, send(id, DaysWidget.PAGE, 1))
        }
        val widths = if (kind == WidgetSize.Day) null else days.widths(width)
        for ((i, region) in REGIONS.withIndex()) {
            val day = if (widths != null) days.first + i else content.today
            val shown = widths != null || i == 0
            setViewVisibility(region, if (shown) View.VISIBLE else View.GONE)
            if (!shown) continue
            setViewLayoutWidth(region, widths?.get(i) ?: width, TypedValue.COMPLEX_UNIT_DIP)
            val opens = widths == null || day == days.open
            setContentDescription(region, describe(content, day, opens))
            setOnClickPendingIntent(region, if (opens) openApp(day) else send(id, DaysWidget.OPEN, day))
        }
    }

    /** What TalkBack says for a day; the open one with what is still to come. */
    private fun describe(content: WidgetContent, day: Int, open: Boolean): String {
        val locale = app.resources.configuration.locales[0]
        val name = DateTimeFormatter.ofPattern("EEEE d MMMM", locale).format(content.data.indexer.date(day))
        val events = content.data.day(day)?.let { it.allDay + it.timed }.orEmpty()
        val count = if (events.isEmpty()) "no events" else if (events.size == 1) "1 event" else "${events.size} events"
        if (!open) return "$name, $count"
        val times = TimeText(locale, DateFormat.is24HourFormat(app), content.data.indexer.zone)
        val coming = events.filterNot { !it.isAllDay && content.isOver(it) }.take(5).joinToString { if (it.isAllDay) it.title else "${times.time(it.start)} ${it.title}" }
        return "$name, open, $count" + if (coming.isEmpty()) "" else ": $coming"
    }

    private fun send(id: Int, action: String, value: Int): PendingIntent = PendingIntent.getBroadcast(
        app, 0,
        Intent(app, DaysWidget::class.java).setAction(action).setData(Uri.parse("calslide:widget/$id/$value"))
            .putExtra(AppWidgetManager.EXTRA_APPWIDGET_ID, id).putExtra(DaysWidget.VALUE, value),
        PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT,
    )

    private fun openApp(day: Int?): PendingIntent = PendingIntent.getActivity(
        app, 0,
        Intent(app, MainActivity::class.java).setData(Uri.parse("calslide:day/${day ?: ""}"))
            .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_CLEAR_TOP or Intent.FLAG_ACTIVITY_SINGLE_TOP)
            .apply { if (day != null) putExtra(MainActivity.DAY, day) },
        PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT,
    )

    // MARK: when to draw again

    /** An alarm for the next event that ends, or midnight, and a job that wakes when a calendar changes. Neither wakes the device. */
    private fun watch(content: WidgetContent?) {
        val jobs = app.getSystemService(JobScheduler::class.java)
        if (content == null) return stopWatching() // granting access goes through the app, which redraws
        val today = content.data.day(content.today)
        val at = WidgetList.nextChange(content.now, today?.timed.orEmpty().map { it.end }, content.data.indexer.startOfDay(content.today + 1))
        app.getSystemService(AlarmManager::class.java).setWindow(AlarmManager.RTC, at, ALARM_WINDOW, tick())
        jobs.schedule(
            JobInfo.Builder(JOB, ComponentName(app, CalendarWatch::class.java))
                .addTriggerContentUri(JobInfo.TriggerContentUri(app.provider.changes, JobInfo.TriggerContentUri.FLAG_NOTIFY_FOR_DESCENDANTS))
                .setTriggerContentUpdateDelay(1_000).setTriggerContentMaxDelay(10_000).build(),
        )
    }

    fun stopWatching() {
        app.getSystemService(JobScheduler::class.java).cancel(JOB)
        app.getSystemService(AlarmManager::class.java).cancel(tick())
    }

    private fun tick(): PendingIntent = PendingIntent.getBroadcast(
        app, 0, Intent(app, DaysWidget::class.java).setAction(DaysWidget.TICK), PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT,
    )

    private companion object {
        /** Around the days, dp; the title row is [HEAD] high. Both as in `widget_days.xml`. */
        const val PADDING = 10f
        const val HEAD = 48f
        const val JOB = 1
        const val ALARM_WINDOW = 10 * 60_000L
        val REGIONS = listOf(R.id.day0, R.id.day1, R.id.day2, R.id.day3, R.id.day4)
    }
}

/** Runs when a calendar app or a sync changed something. A job for changes is good for one of them, so every redraw asks again. */
class CalendarWatch : JobService() {
    override fun onStartJob(params: JobParameters): Boolean {
        (application as CalSlideApplication).widgets.refresh { jobFinished(params, false) }
        return true
    }

    /** Asking again replaces the running job, which stops it: the redraw goes on all the same. */
    override fun onStopJob(params: JobParameters): Boolean = false
}
