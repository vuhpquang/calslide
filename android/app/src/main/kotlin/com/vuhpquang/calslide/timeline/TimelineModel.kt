package com.vuhpquang.calslide.timeline

import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableFloatStateOf
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.setValue
import androidx.compose.runtime.withFrameNanos
import com.vuhpquang.calslide.core.CalEvent
import com.vuhpquang.calslide.core.Column
import com.vuhpquang.calslide.core.ColumnLayout
import com.vuhpquang.calslide.core.DayIndexer
import com.vuhpquang.calslide.core.SlideStyle
import com.vuhpquang.calslide.core.SlideTouch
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
 * What the timeline shows and how it moves. All input lands here; the canvas only draws from it. Widths and
 * positions are in dp, days are fractional indices. Lives as long as the process, so folding the phone or
 * rotating it changes nothing but the width.
 */
class TimelineModel(
    private val prefs: Prefs,
    private val store: CalendarStore,
    private val used: (Feature) -> Unit = {},
    private val today: () -> LocalDate = LocalDate::now,
    private val firstDayOfWeek: () -> DayOfWeek = { WeekFields.of(Locale.getDefault()).firstDayOfWeek },
) {
    var span by mutableStateOf(TimeSpan(0.0, 14.0))
        private set
    /** The day that is open, or is opening. */
    var openDay by mutableStateOf<Int?>(null)
        private set
    /** Bumps on every animation step: a draw that reads it is redrawn. */
    var frame by mutableIntStateOf(0)
        private set
    /** How far the open day's agenda is scrolled, dp. */
    var scroll by mutableFloatStateOf(0f)
        private set
    /** Set while drawing the open day: how far it can scroll. */
    var maxScroll = 0f

    private var selectedEvent by mutableStateOf<CalEvent?>(null)
    /** The event whose details show. Meanwhile a hovering pointer moves nothing, so the details stay beside it. */
    var selected: CalEvent?
        get() = selectedEvent
        set(v) {
            selectedEvent = v
            if (v != null && leaving > 0) {
                leaving = 0.0
                heldHover = true
                heldX = null
            }
            if (v == null && heldHover) {
                heldHover = false
                hover(heldX)
            }
        }

    /** Fires as a sliding finger opens another day. */
    var onDayTick: () -> Unit = {}
    var reduceMotion = false

    private val focus = Spring(0.0)
    private val openness = Spring(0.0)
    private val start = Spring(0.0)
    private val days = Spring(14.0)
    private var width = 0.0
    private var ready = false
    private var touch: SlideTouch? = null
    private var touchX = 0.0
    private var edgeArmed = false
    private var moving = false
    private var wide = false
    /** A pointer hovers over the days, at [hoverX] unless something else moved the open day since. */
    private var hovering = false
    private var hoverX: Double? = null
    /** Seconds until a pointer that went away closes its day; 0 while none is leaving. */
    private var leaving = 0.0
    private var heldHover = false
    private var heldX: Double? = null
    /** The other window class's span, and the day it was read around. */
    private var parked: Pair<Int, TimeSpan>? = null

    val indexer: DayIndexer get() = store.data.value.indexer
    val todayIndex: Int get() = indexer.index(today())
    val openProgress: Double get() = openness.value
    val focusDay: Double get() = focus.value
    val isSliding: Boolean get() = touch != null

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

    private fun defaultDays(): Double = if (wide) 31.0 else 14.0

    private fun restore() {
        ready = true
        val count = (prefs.spanDays(wide) ?: defaultDays()).coerceIn(TimeSpan.MIN_DAYS, TimeSpan.MAX_DAYS)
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

    fun save() {
        if (!ready) return
        prefs.saveSpanDays(wide, days.target)
        val open = openDay
        prefs.view = SavedView(
            start = indexer.date(Math.round(start.target).toInt()), openDay = open?.let(indexer::date),
            openWasToday = open == todayIndex, savedOn = today(),
        )
    }

    /** The time zone changed: same dates, new indices are identical because day 0 is a date. Just redraw. */
    fun refreshDay() {
        frame++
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

    fun open(day: Int) {
        used(Feature.DayOpened)
        hoverX = null
        if (openDay != day) scroll = 0f
        openDay = day
        if (openness.value == 0.0) focus.snap(day + 0.5) else focus.target = day + 0.5
        openness.target = 1.0
        kick()
    }

    fun close() {
        openDay = null
        openness.target = 0.0
        kick()
    }

    fun step(direction: Int) {
        val day = (openDay ?: (middleDay() - direction)) + direction
        if (day < span.start || day >= span.end) moveTo(span.panned(direction * floor(span.dayCount / 2)))
        open(day)
    }

    // MARK: a pointer over the days

    /**
     * A pen or mouse is at [x] dp (null: it went away). As on the Mac, the day under it opens and the day closes
     * when it leaves, or points at the hours. A finger can't hover, so a day it opened stays open until a pointer
     * takes over.
     */
    fun hover(x: Double?) {
        if (selected != null) {
            heldHover = true
            heldX = x
            return
        }
        if (x == null) {
            hoverX = null
            // Pens drop out for a few frames, also right before and after they touch.
            if (hovering && leaving == 0.0) leaving = LEAVE_AFTER
            wake()
            return
        }
        leaving = 0.0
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

    /** A pen or a mouse button went down: whatever hovered there has not left. True when something did. */
    fun pointerDown(): Boolean {
        leaving = 0.0
        return hovering
    }

    /**
     * A pen or a mouse button let go. [hovered]: it was hovering before it pressed, so it is about to hover again
     * or has left. A pen that can't hover leaves its day open, like a finger.
     */
    fun pointerUp(hovered: Boolean) {
        if (hovered) return hover(null)
        hovering = false
        hoverX = null
        save()
    }

    fun penSeen() = used(Feature.PenHover)

    /** Fingers take over from a pointer. */
    private fun dropPointer() {
        hovering = false
        hoverX = null
        leaving = 0.0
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
    fun page(direction: Int) {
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

    /** What Esc does on the timeline; false when nothing was open. */
    fun closeOne(): Boolean {
        when {
            selected != null -> selected = null
            openDay != null -> { hoverX = null; close(); save() }
            else -> return false
        }
        return true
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
    fun jump(day: Int) {
        used(Feature.YearBand)
        halt()
        hoverX = null
        openness.target = 0.0
        openDay = null
        place(span.centered(day).aligned())
        kick()
    }

    fun goToday() {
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

    // MARK: agenda scrolling

    fun scrollBy(dy: Float): Boolean {
        val next = (scroll - dy).coerceIn(0f, maxScroll.coerceAtLeast(0f))
        val moved = next != scroll
        scroll = next
        return moved
    }

    // MARK: motion

    /** The canvas runs this for as long as it is on screen; it sleeps until something has to move. */
    suspend fun runMotion() {
        val signal = kotlinx.coroutines.channels.Channel<Unit>(kotlinx.coroutines.channels.Channel.CONFLATED)
        wake = { signal.trySend(Unit) }
        wake()
        for (s in signal) {
            var last = 0L
            moving = true
            while (moving) withFrameNanos { now ->
                val dt = if (last == 0L) 1.0 / 120 else ((now - last) / 1e9).coerceIn(0.0, 0.05)
                last = now
                moving = advance(dt)
            }
        }
    }

    private var wake: () -> Unit = {}

    /** Something the canvas animates itself needs another frame. */
    fun nudge() = wake()

    private fun kick() {
        if (reduceMotion && touch == null) {
            for (s in listOf(focus, openness, start, days)) s.snap(s.target)
            span = TimeSpan(start.value, days.value)
            hoverX?.let(::follow)
            focus.snap(focus.target)
            frame++
        }
        wake()
    }

    /** One step; true while something still moves. */
    internal fun advance(dt: Double): Boolean {
        if (leaving > 0) {
            leaving -= dt
            if (leaving <= 0) {
                leaving = 0.0
                hovering = false
                if (openDay != null) {
                    close()
                    save()
                }
            }
        }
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
        return leaving > 0 || edge != 0.0 || !(focus.settled && openness.settled && start.settled && days.settled)
    }

    private companion object {
        /** How far a flick carries, in seconds of its speed. */
        const val GLIDE = 0.28
        const val GLIDE_OMEGA = 14.0
        /** The Mac's zoom per scrolled point. */
        const val ZOOM_PER_DP = 0.0025
        const val LEAVE_AFTER = 0.15
    }
}
