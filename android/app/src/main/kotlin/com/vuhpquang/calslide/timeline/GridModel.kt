package com.vuhpquang.calslide.timeline

import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.setValue
import com.vuhpquang.calslide.core.DayIndexer
import com.vuhpquang.calslide.core.GridLayout
import com.vuhpquang.calslide.core.GridSlide
import com.vuhpquang.calslide.core.MonthGrid
import com.vuhpquang.calslide.core.Spring
import com.vuhpquang.calslide.core.TileFocus
import com.vuhpquang.calslide.data.CalendarStore
import com.vuhpquang.calslide.data.LaunchView
import com.vuhpquang.calslide.data.Prefs
import com.vuhpquang.calslide.data.SavedView
import com.vuhpquang.calslide.usage.Feature
import java.time.DayOfWeek
import java.time.LocalDate
import java.time.YearMonth
import java.time.temporal.WeekFields
import java.util.Locale
import kotlin.math.abs
import kotlin.math.floor
import kotlin.math.sign

/** The month grid: which month shows, and how its open day moves. Sizes are in dp. */
class GridModel(
    prefs: Prefs,
    store: CalendarStore,
    used: (Feature) -> Unit = {},
    today: () -> LocalDate = LocalDate::now,
    private val firstDayOfWeek: () -> DayOfWeek = { WeekFields.of(Locale.getDefault()).firstDayOfWeek },
) : DayModel(prefs, store, used, today) {
    /** Any day of the month that shows. */
    private var month by mutableStateOf(0)
    private var shown: Pair<List<Any>, MonthGrid>? = null
    val grid: MonthGrid
        get() {
            val key = listOf(month, indexer, firstDayOfWeek())
            shown?.takeIf { it.first == key }?.let { return it.second }
            return MonthGrid.of(month, indexer, firstDayOfWeek()).also { shown = key to it }
        }

    private val column = Spring(0.5)
    private val row = Spring(0.5)
    private val openness = Spring(0.0)
    /** ±1 as another month comes in, 0 at rest. */
    private val turn = Spring(0.0)
    val openProgress: Double get() = openness.value
    val focus: TileFocus get() = TileFocus(column.value, row.value)
    val turning: Double get() = turn.value

    private var width = 0.0
    private var height = 0.0
    private var top = 0.0
    private var textScale = 1.0
    /** Tiles that open where they are, instead of the phone's open week. */
    private var tiles = false
    private var ready = false
    private var slide: GridSlide? = null
    /** Where a pointer hovers over the tiles, unless something else moved the open day since. */
    private var pointer: Pair<Double, Double>? = null

    override val visibleDays: IntRange get() = grid.weeks.first().first()..grid.weeks.last().last()
    override val from: Double get() = grid.monthDays.first.toDouble()
    override val until: Double get() = grid.monthDays.last + 1.0
    override fun title(indexer: DayIndexer, locale: Locale, short: Boolean): String = grid.title(locale, short)

    // MARK: size and saved state

    /** The weeks start at [top] and have [height]; [tiles] goes by the window. */
    fun setSize(width: Double, height: Double, top: Double, tiles: Boolean, textScale: Double) {
        if (width <= 0 || height <= 0) return
        this.width = width
        this.height = height
        this.top = top
        this.tiles = tiles
        this.textScale = textScale
        if (!ready) restore()
        frame++
    }

    fun layout(): GridLayout =
        if (tiles) GridLayout.tiles(grid, width, height, top, focus, openness.value, textScale)
        else GridLayout.weeks(grid, width, height, top, focus, openness.value, textScale)

    private fun restore() {
        ready = true
        val saved = prefs.view.takeIf { prefs.launchView == LaunchView.LeftOff }
        val t = todayIndex
        // Someone who left the app on "today" wants today again tomorrow, not yesterday.
        if (saved == null || (saved.openWasToday && saved.savedOn != today())) return place(t, t)
        val day = saved.openDay?.let(indexer::index)
        place(day ?: indexer.index(saved.start), day)
    }

    override fun save() {
        if (!ready) return
        prefs.view = SavedView(indexer.date(grid.monthDays.first), openDay?.let(indexer::date), openDay == todayIndex, today())
    }

    override fun take(from: DayModel) {
        ready = true
        val t = todayIndex
        val near = if (t >= from.from && t < from.until) t else floor((from.from + from.until) / 2).toInt()
        place(from.openDay ?: near, from.openDay)
    }

    override fun arrive(day: Int) {
        if (ready) open(day) else { ready = true; place(day, day) }
        save()
    }

    private fun place(near: Int, open: Int?) {
        halt()
        month = near
        openDay = open
        scroll = 0f
        openness.snap(if (open == null) 0.0 else 1.0)
        turn.snap(0.0)
        open?.let(::centre)
        frame++
    }

    private fun centre(day: Int) {
        val at = grid.position(day) ?: return
        column.snap(at.col + 0.5)
        row.snap(at.row + 0.5)
    }

    // MARK: opening days

    override fun open(day: Int) {
        used(Feature.DayOpened)
        pointer = null
        summaryFollows(day)
        aim(day, 0.5, 0.0)
        openness.target = 1.0
        kick()
    }

    override fun close() {
        openDay = null
        openness.target = 0.0
        kick()
    }

    override fun reveal(day: Int) = open(day)

    override fun step(direction: Int) {
        val t = todayIndex
        val from = openDay ?: ((if (t in grid.monthDays) t else grid.monthDays.first) - direction)
        open(from + direction)
    }

    /** Heads for [day], turning the month when the grid doesn't show it. The parts are a slide's, between two days or weeks. */
    private fun aim(day: Int, dayPart: Double, weekPart: Double) {
        if (openDay != day) scroll = 0f
        openDay = day
        val wasShown = grid.position(day) != null
        if (!wasShown) show(day)
        val at = grid.position(day) ?: return
        // The first and last week have nothing beyond them to share the frame with.
        val week = (at.row + 0.5 + weekPart).coerceIn(0.5, grid.weeks.size - 0.5)
        if (openness.value == 0.0 || !wasShown) {
            column.snap(at.col + dayPart)
            row.snap(week)
        } else {
            column.target = at.col + dayPart
            row.target = week
        }
    }

    /** Puts another month up, coming in from the side it lies on. */
    private fun show(day: Int) {
        val by = day - grid.monthDays.first
        month = day
        if (!reduceMotion) turn.snap(sign(by.toDouble()))
        turn.target = 0.0
    }

    // MARK: the slide

    /** A finger lands at ([x], [y]) and starts to slide, from the open day or, with none, from the day under it. */
    fun beginSlide(x: Double, y: Double, inFrame: Boolean) {
        val from = openDay?.takeIf { it in visibleDays } ?: layout().dayAt(x, y) ?: return
        halt()
        dropPointer()
        slide = GridSlide(x, y, from, width / 7, sidewaysOnly = inFrame)
        openness.target = 1.0
        slide(x, y)
    }

    fun slide(x: Double, y: Double) {
        val s = slide ?: return
        s.move(x, y)
        val opens = s.day != openDay
        aim(s.day, s.dayPart, s.weekPart)
        if (opens) {
            summaryFollows(s.day)
            onDayTick()
        }
        kick()
    }

    fun endSlide() {
        if (slide == null) return
        used(Feature.DayOpened)
        slide = null
        openDay?.let { aim(it, 0.5, 0.0) }
        kick()
        save()
    }

    private fun halt() {
        slide = null
    }

    // MARK: a pointer over the tiles

    /**
     * A pen or mouse is at ([x], [y]). As on the timeline, the tile under it opens. On the phone's grid it doesn't:
     * the frame would push the weeks around under it, so there a click opens the day.
     */
    fun hover(x: Double, y: Double) {
        if (!tiles) return
        if (selected != null) {
            held = { hover(x, y) }
            return
        }
        pointerStays()
        hovering = true
        pointer = x to y
        if (layout().dayAt(x, y) == null) {
            pointer = null
            if (openDay != null) close()
            return
        }
        follow()
        kick()
    }

    override fun forgetPointer() {
        pointer = null
    }

    private fun follow() {
        val (x, y) = pointer ?: return
        val day = layout().dayAt(x, y) ?: return
        if (openness.target == 1.0 && day == openDay) return
        if (day != openDay) used(Feature.DayOpened)
        aim(day, 0.5, 0.0)
        openness.target = 1.0
    }

    // MARK: months

    override fun page(direction: Int) {
        used(Feature.Navigation)
        go(grid.month.plusMonths(direction.toLong()))
        save()
    }

    /** The open day stays open only while its month shows. */
    fun go(to: YearMonth) {
        if (to == grid.month) return
        halt()
        pointer = null
        openDay = null
        openness.snap(0.0)
        show(indexer.index(to.atDay(1)))
        kick()
    }

    private var scrolled = 0.0

    /** A wheel or a trackpad moved by [dp] (positive: later); every [per] dp turn the month once. */
    fun scrollMonths(dp: Double, per: Double) {
        if (scrolled != 0.0 && sign(dp) != sign(scrolled)) scrolled = 0.0
        scrolled += dp
        if (abs(scrolled) < per) return
        page(if (scrolled > 0) 1 else -1)
        scrolled = 0.0
    }

    fun settleScroll() {
        scrolled = 0.0
    }

    override fun jump(day: Int) {
        used(Feature.YearBand)
        val to = YearMonth.from(indexer.date(day))
        if (to != grid.month) {
            go(to)
            turn.snap(0.0)
        }
        frame++
    }

    override fun goToday() {
        used(Feature.Today)
        open(todayIndex)
        save()
    }

    // MARK: motion

    private fun kick() {
        if (reduceMotion && slide == null) {
            for (s in listOf(column, row, openness, turn)) s.snap(s.target)
            frame++
        }
        nudge()
    }

    override fun advance(dt: Double): Boolean {
        val leaves = leave(dt)
        val all = listOf(column, row, openness, turn)
        for (s in all) if (reduceMotion) s.snap(s.target) else s.step(dt)
        // Opening a tile moves the others: a pointer that rests still ends up inside the open one.
        follow()
        frame++
        return leaves || !all.all { it.settled }
    }
}
