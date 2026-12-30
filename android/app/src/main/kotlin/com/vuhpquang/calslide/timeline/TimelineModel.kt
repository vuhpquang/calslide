package com.vuhpquang.calslide.timeline

import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.setValue
import com.vuhpquang.calslide.core.Column
import com.vuhpquang.calslide.core.ColumnLayout
import com.vuhpquang.calslide.core.DayIndexer
import com.vuhpquang.calslide.core.SlideStyle
import com.vuhpquang.calslide.core.SlideTouch
import com.vuhpquang.calslide.core.SpanTitle
import com.vuhpquang.calslide.core.Spring
import com.vuhpquang.calslide.core.TimeSpan
import com.vuhpquang.calslide.data.CalendarStore
import com.vuhpquang.calslide.data.LaunchView
import com.vuhpquang.calslide.data.Prefs
import com.vuhpquang.calslide.data.SavedView
import com.vuhpquang.calslide.usage.Feature
import java.time.DayOfWeek
import java.time.LocalDate
import java.time.temporal.TemporalAdjusters
import java.time.temporal.WeekFields
import java.util.Locale
import kotlin.math.floor

enum class ZoomPreset(val label: String) {
    Week("1 week"), TwoWeeks("2 weeks"), Month("Month"), Quarter("3 months"), Year("Year")
}

/**
 * What the timeline shows and how it moves. Widths and positions are in dp, days are fractional indices. Lives as
 * long as the process, so folding the phone or rotating it changes nothing but the width.
 */
class TimelineModel(
    prefs: Prefs,
    store: CalendarStore,
    used: (Feature) -> Unit = {},
    today: () -> LocalDate = LocalDate::now,
    private val firstDayOfWeek: () -> DayOfWeek = { WeekFields.of(Locale.getDefault()).firstDayOfWeek },
) : DayModel(prefs, store, used, today) {
    var span by mutableStateOf(TimeSpan(0.0, 14.0))
        private set

    private val focus = Spring(0.0)
    private val openness = Spring(0.0)
    private val start = Spring(0.0)
    private val days = Spring(14.0)
    private var width = 0.0
    private var ready = false
    private var touch: SlideTouch? = null
    private var touchX = 0.0
    private var edgeArmed = false
    private var wide = false
    /** Where a pointer hovers over the days, unless something else moved the open day since. */
    private var hoverX: Double? = null
    /** What the month grid handed over before this had a width: a day to show, and the open one. */
    private var taken: Pair<Int, Int?>? = null
    /** The other window class's span, and the day it was read around. */
    private var parked: Pair<Int, TimeSpan>? = null

    val openProgress: Double get() = openness.value
    val focusDay: Double get() = focus.value
    val isSliding: Boolean get() = touch != null

    override val visibleDays: IntRange get() = span.visibleDays
    override val from: Double get() = span.start
    override val until: Double get() = span.end
    override fun title(indexer: DayIndexer, locale: Locale): String = SpanTitle.make(span, indexer, locale, openDay)

    // MARK: size and saved state

    /** [dp] is what the days have; [isWide] goes by the window, so the hours or the calendars never change the zoom. */
    fun setWidth(dp: Double, isWide: Boolean) {
        if (dp <= 0 || (dp == width && isWide == wide)) return
        val before = width
        val wasWide = wide
        width = dp
        wide = isWide
        if (!ready) {
            restore()
        } else if (before > 0 && wasWide != wide) {
            // Folded ↔ unfolded, split ↔ full: that size's own zoom, around the day being read. Coming back
            // without having gone anywhere finds the same days again.
            val here = TimeSpan(start.target, days.target)
            val anchor = openDay ?: middleDay()
            val back = parked?.takeIf { it.first == anchor }?.second
            val count = prefs.spanDays(wide) ?: defaultDays()
            val next = back ?: span.copy(dayCount = count).centered(anchor).aligned()
            place(next)
            parked = (openDay ?: middleDay()) to here
        }
        frame++
    }

    override fun take(from: DayModel) {
        val t = todayIndex
        val near = from.openDay ?: if (t >= from.from && t < from.until) t else from.from.toInt()
        if (width <= 0) {
            taken = near to from.openDay
            return
        }
        // Back from a look at the month: the same days as before, unless it moved on.
        val here = TimeSpan(start.target, days.target)
        if (near >= here.start && near < here.end) place(here) else place(spanAround(near, days.target))
        reopen(from.openDay)
    }

    override fun arrive(day: Int) {
        if (width <= 0) taken = day to day else { reveal(day); save() }
    }

    private fun reopen(day: Int?) {
        openDay = null
        openness.snap(0.0)
        day?.let(::openNow)
        frame++
    }

    private fun defaultDays(): Double = if (wide) 31.0 else 14.0

    private fun restore() {
        ready = true
        val count = (prefs.spanDays(wide) ?: defaultDays()).coerceIn(TimeSpan.MIN_DAYS, TimeSpan.MAX_DAYS)
        taken?.let { (near, open) ->
            taken = null
            place(spanAround(near, count))
            return reopen(open)
        }
        val saved = prefs.view.takeIf { prefs.launchView == LaunchView.LeftOff }
        val t = todayIndex
        if (saved == null) {
            place(spanAround(t, count))
            openNow(t)
            return
        }
        val from = indexer.index(saved.start)
        // Someone who left the app on "today" wants today again tomorrow, not yesterday.
        if (saved.openWasToday && saved.savedOn != today()) {
            place(if (t < from + count - 1) TimeSpan(from.toDouble(), count) else spanAround(t, count))
            openNow(t)
        } else {
            place(TimeSpan(from.toDouble(), count))
            saved.openDay?.let { d -> indexer.index(d).takeIf { it in span.visibleDays }?.let(::openNow) }
        }
    }

    override fun save() {
        if (!ready) return
        prefs.saveSpanDays(wide, days.target)
        val open = openDay
        prefs.view = SavedView(
            start = indexer.date(Math.round(start.target).toInt()), openDay = open?.let(indexer::date),
            openWasToday = open == todayIndex, savedOn = today(),
        )
    }

    // MARK: layout

    fun columns(): List<Column> =
        ColumnLayout.columns(span, width, focus.value, openness.value, SlideStyle.forWidth(width, wide))

    private fun middleDay(): Int = floor(span.start + span.dayCount / 2).toInt()

    private fun place(s: TimeSpan) {
        span = s
        start.snap(s.start)
        days.snap(s.dayCount)
    }

    /** The span a tap on Today or a preset shows: whole weeks when short, the month when month-sized. */
    private fun spanAround(day: Int, count: Double): TimeSpan {
        val date = indexer.date(day)
        val first = when {
            count <= 21 -> date.with(TemporalAdjusters.previousOrSame(firstDayOfWeek()))
            count in 28.0..31.0 -> date.with(TemporalAdjusters.firstDayOfMonth())
            else -> return TimeSpan(0.0, count).centered(day).aligned()
        }
        return TimeSpan(indexer.index(first).toDouble(), count)
    }

    // MARK: opening days

    private fun openNow(day: Int) {
        openDay = day
        focus.snap(day + 0.5)
        openness.snap(1.0)
        scroll = 0f
    }

    override fun open(day: Int) {
        used(Feature.DayOpened)
        hoverX = null
        summaryFollows(day)
        if (openDay != day) scroll = 0f
        openDay = day
        if (openness.value == 0.0) focus.snap(day + 0.5) else focus.target = day + 0.5
        openness.target = 1.0
        kick()
    }

    override fun close() {
        openDay = null
        openness.target = 0.0
        kick()
    }

    override fun step(direction: Int) {
        reveal((openDay ?: (middleDay() - direction)) + direction)
    }

    override fun reveal(day: Int) {
        val there = TimeSpan(start.target, days.target)
        val half = floor(there.dayCount / 2)
        when {
            day >= there.start && day < there.end -> {}
            day < there.start && day >= there.start - half -> moveTo(there.panned(-half))
            day >= there.end && day < there.end + half -> moveTo(there.panned(half))
            else -> {
                place(spanAround(day, there.dayCount))
                focus.snap(day + 0.5)
                openness.snap(0.0)
            }
        }
        open(day)
    }

    // MARK: a pointer over the days

    /**
     * A pen or mouse is at [x] dp (null: it went away). As on the Mac, the day under it opens and the day closes
     * when it leaves, or points at the hours. A finger can't hover, so a day it opened stays open until a pointer
     * takes over.
     */
    fun hover(x: Double?) {
        if (x == null) {
            hoverX = null
            return pointerGone()
        }
        if (selected != null) {
            held = { hover(x) }
            return
        }
        pointerStays()
        hovering = true
        if (x < 0 || x >= width) {
            hoverX = null
            if (openDay != null) close()
            return
        }
        hoverX = x
        follow(x)
        kick()
    }

    override fun pointerGone() {
        hoverX = null
        super.pointerGone()
    }

    override fun forgetPointer() {
        hoverX = null
    }

    private fun follow(x: Double) {
        val day = ColumnLayout.columnAt(columns(), x)?.day ?: return
        if (openness.target == 1.0 && day == openDay) return
        if (day != openDay) {
            scroll = 0f
            openDay = day
            used(Feature.DayOpened)
        }
        if (openness.value == 0.0) focus.snap(day + 0.5) else focus.target = day + 0.5
        openness.target = 1.0
    }

    // MARK: wheel, trackpad and keys

    /** A page of days earlier or later. */
    override fun page(direction: Int) {
        used(Feature.Navigation)
        val next = TimeSpan(start.target, days.target).paged(direction).aligned()
        moveTo(next)
        openDay?.let { if (hoverX == null && it !in next.visibleDays) close() }
        save()
    }

    /** Sideways scrolling, in dp (positive: later days). [settleScroll] ends it. */
    fun scrollDays(dx: Double) {
        if (width <= 0) return
        moveTo(TimeSpan(start.target, days.target).panned(dx / width * days.target))
    }

    /** Scrolling up and down zooms around the pointer, as on the Mac (positive dp: more days). */
    fun scrollZoom(dy: Double, x: Double) {
        if (width <= 0) return
        moveTo(TimeSpan(start.target, days.target).zoomed(kotlin.math.exp(dy * ZOOM_PER_DP), x / width))
    }

    /** A trackpad pinch, [factor] > 1 with the fingers moving apart. */
    fun pinch(factor: Double, x: Double) {
        if (width <= 0) return
        moveTo(TimeSpan(start.target, days.target).zoomed(1 / factor, x / width))
    }

    /** The wheel rests: whole days again. */
    fun settleScroll() {
        val count = Math.round(days.target).toDouble()
        used(if (count == days.target) Feature.Navigation else Feature.Zoom)
        val next = TimeSpan(Math.round(start.target).toDouble(), count)
        moveTo(next)
        openDay?.let { if (hoverX == null && it !in next.visibleDays) close() }
        save()
    }

    // MARK: the slide

    /** A finger at [x] dp starts to slide: from the open day, wherever the finger is, or from the day under it when none is open. */
    fun beginSlide(x: Double) {
        val under = ColumnLayout.columnAt(columns(), x)?.day ?: return
        val from = openDay?.takeIf { it in span.visibleDays } ?: under
        halt()
        dropPointer()
        touch = SlideTouch(x, from + 0.5)
        touchX = x
        edgeArmed = SlideTouch.edgePan(x, width, span.dayCount) == 0.0
        if (openness.value == 0.0) focus.snap(from + 0.5)
        openness.target = 1.0
        slide(x)
    }

    fun slide(x: Double) {
        val t = touch ?: return
        touchX = x
        if (!edgeArmed && SlideTouch.edgePan(x, width, span.dayCount) == 0.0) edgeArmed = true
        val next = t.move(x, span, width)
        if (next != span) {
            focus.shift(next.start - span.start)
            place(next)
        }
        aim(t.focus)
        kick()
    }

    private fun aim(at: Double) {
        focus.target = at
        val day = floor(at).toInt()
        if (day != openDay) {
            openDay = day
            scroll = 0f
            summaryFollows(day)
            onDayTick()
        }
    }

    fun endSlide() {
        used(Feature.DayOpened)
        touch = null
        openDay?.let { focus.target = it + 0.5 }
        val rest = openDay?.let(span::restingOn) ?: span.aligned()
        if (rest != span) moveTo(rest)
        kick()
        save()
    }

    // MARK: pan and zoom

    /** Fingers move the strip itself: the open day folds away so dates stay glued to them. */
    fun beginMove() {
        halt()
        hoverX = null
        openness.target = 0.0
        kick()
    }

    fun move(centroidX: Double, panX: Double, zoom: Double) {
        if (width <= 0) return
        val next = (if (zoom != 1.0 && zoom > 0) span.zoomed(1 / zoom, centroidX / width) else span)
        place(next.panned(-panX / width * next.dayCount))
    }

    /** [velocityX] in dp/s. Glides to whole days, then opens the day again if it is still in view. */
    fun endMove(velocityX: Double) {
        used(if (span.dayCount == Math.rint(span.dayCount)) Feature.Navigation else Feature.Zoom)
        val throwDays = -velocityX / width * span.dayCount * GLIDE
        val count = Math.round(span.dayCount).toDouble()
        val limit = span.dayCount * 1.5
        moveTo(TimeSpan(Math.round(span.start + throwDays.coerceIn(-limit, limit)).toDouble(), count))
        val open = openDay
        if (open != null && open >= start.target && open < start.target + days.target) {
            focus.snap(open + 0.5)
            openness.target = 1.0
        } else {
            openDay = null
        }
        kick()
        save()
    }

    private fun halt() {
        start.snap(span.start)
        days.snap(span.dayCount)
    }

    private fun moveTo(target: TimeSpan) {
        start.target = target.start
        days.target = target.dayCount
        kick()
    }

    /** Centres [day] (the year band). */
    override fun jump(day: Int) {
        used(Feature.YearBand)
        halt()
        hoverX = null
        openness.target = 0.0
        openDay = null
        place(span.centered(day).aligned())
        kick()
    }

    override fun goToday() {
        used(Feature.Today)
        val t = todayIndex
        val target = if (t >= span.start && t <= span.end - 1) span.aligned() else spanAround(t, days.target)
        if (kotlin.math.abs(target.start - span.start) > span.dayCount * 2) {
            place(target)
            openNow(t)
            openness.snap(0.0)
        } else {
            moveTo(target)
        }
        open(t)
        save()
    }

    fun zoomTo(preset: ZoomPreset) {
        used(Feature.Zoom)
        val day = openDay ?: middleDay()
        val date = indexer.date(day)
        val target = when (preset) {
            ZoomPreset.Week -> spanAround(day, 7.0)
            ZoomPreset.TwoWeeks -> spanAround(day, 14.0)
            ZoomPreset.Month -> TimeSpan.month(day, indexer)
            ZoomPreset.Quarter -> TimeSpan(indexer.index(date.withDayOfMonth(1).minusMonths(1)).toDouble(), 92.0)
            ZoomPreset.Year -> TimeSpan(indexer.index(date.withDayOfYear(1)).toDouble(), date.lengthOfYear().toDouble())
        }
        moveTo(target)
        save()
    }

    val canZoomIn: Boolean get() = span.dayCount > TimeSpan.MIN_DAYS + 0.01
    val canZoomOut: Boolean get() = span.dayCount < TimeSpan.MAX_DAYS - 0.01

    fun zoomBy(factor: Double) {
        used(Feature.Zoom)
        val s = TimeSpan(start.target, days.target).let { it.zoomed(factor, ((openDay ?: middleDay()) + 0.5 - it.start) / it.dayCount) }
        moveTo(TimeSpan(Math.round(s.start).toDouble(), Math.round(s.dayCount).toDouble()))
        save()
    }

    // MARK: motion

    private fun kick() {
        if (reduceMotion && touch == null) {
            for (s in listOf(focus, openness, start, days)) s.snap(s.target)
            span = TimeSpan(start.value, days.value)
            hoverX?.let(::follow)
            focus.snap(focus.target)
            frame++
        }
        nudge()
    }

    /** One step; true while something still moves. */
    override fun advance(dt: Double): Boolean {
        val leaves = leave(dt)
        val t = touch
        var edge = 0.0
        if (t != null && edgeArmed) {
            edge = SlideTouch.edgePan(touchX, width, span.dayCount) * dt
            if (edge != 0.0) {
                place(span.panned(edge))
                focus.shift(edge)
                t.shift(edge)
                aim(t.focus)
            }
        }
        if (reduceMotion) {
            focus.snap(focus.target)
            openness.snap(openness.target)
        } else {
            focus.step(dt)
            openness.step(dt)
        }
        if (!start.settled || !days.settled) {
            start.step(dt, GLIDE_OMEGA)
            days.step(dt, GLIDE_OMEGA)
            span = TimeSpan(start.value, days.value)
        }
        // Opening a day moves the others, and so does a glide: a pointer that rests still ends up inside the open day.
        hoverX?.let(::follow)
        frame++
        return leaves || edge != 0.0 || !(focus.settled && openness.settled && start.settled && days.settled)
    }

    private companion object {
        /** How far a flick carries, in seconds of its speed. */
        const val GLIDE = 0.28
        const val GLIDE_OMEGA = 14.0
        /** The Mac's zoom per scrolled point. */
        const val ZOOM_PER_DP = 0.0025
    }
}
