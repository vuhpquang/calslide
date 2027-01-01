package com.vuhpquang.calslide.timeline

import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableFloatStateOf
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.setValue
import androidx.compose.runtime.withFrameNanos
import com.vuhpquang.calslide.core.CalEvent
import com.vuhpquang.calslide.core.DayIndexer
import com.vuhpquang.calslide.data.CalendarStore
import com.vuhpquang.calslide.data.Prefs
import com.vuhpquang.calslide.usage.Feature
import kotlinx.coroutines.channels.Channel
import java.time.LocalDate
import java.util.Locale

/**
 * What the days' views share: the open day, its scrolled agenda, the details and the summary that show, and the
 * loop that moves things. All input lands in a model; the canvas only draws from it. Lives as long as the process.
 */
abstract class DayModel(
    protected val prefs: Prefs,
    protected val store: CalendarStore,
    protected val used: (Feature) -> Unit,
    protected val today: () -> LocalDate,
) {
    /** The day that is open, or is opening. */
    var openDay by mutableStateOf<Int?>(null)
        protected set
    /** Bumps on every animation step: a draw that reads it is redrawn. */
    var frame by mutableIntStateOf(0)
        protected set
    /** How far the open day's agenda is scrolled, dp. */
    var scroll by mutableFloatStateOf(0f)
        protected set
    /** Set while drawing the open day: how far it can scroll. */
    var maxScroll = 0f

    /** Fires as a sliding finger opens another day. */
    var onDayTick: () -> Unit = {}
    var reduceMotion = false

    val indexer: DayIndexer get() = store.data.value.indexer
    val todayIndex: Int get() = indexer.index(today())

    // MARK: what shows

    abstract val visibleDays: IntRange
    /** The part of the year in view, for its overview: a fractional start and end while the days move. */
    abstract val from: Double
    abstract val until: Double
    /** What is in view, in words; [short] for a toolbar without room for all of it. */
    abstract fun title(indexer: DayIndexer, locale: Locale, short: Boolean = false): String

    // MARK: going places

    abstract fun open(day: Int)
    abstract fun close()
    /** Opens [day], going there first when it isn't in view. */
    abstract fun reveal(day: Int)
    /** The day before or after the open one. */
    abstract fun step(direction: Int)
    /** Earlier or later by what is in view. */
    abstract fun page(direction: Int)
    abstract fun goToday()
    /** Shows the part of the year around [day] without opening it. */
    abstract fun jump(day: Int)
    abstract fun save()

    /** Opens [day] for someone who comes from outside the app, which may not have been on screen yet. */
    abstract fun arrive(day: Int)

    /** The other view was up until now: shows the same part of the year, with the same day open. */
    protected abstract fun take(from: DayModel)

    fun takeOver(from: DayModel) {
        take(from)
        summaryDay = from.summaryDay
        from.summaryDay = null
        from.selected = null
        save()
    }

    // MARK: an event's details

    private var selectedEvent by mutableStateOf<CalEvent?>(null)
    /** The event whose details show. Meanwhile a hovering pointer moves nothing, so the details stay beside it. */
    var selected: CalEvent?
        get() = selectedEvent
        set(v) {
            selectedEvent = v
            if (v != null && leaving > 0) {
                leaving = 0.0
                held = { pointerGone() }
            }
            if (v == null) held?.let {
                held = null
                it()
            }
        }

    // MARK: the day's summary

    /** The day whose summary shows, null while it is closed. It follows the days a finger or a key opens. */
    var summaryDay by mutableStateOf<Int?>(null)
        private set

    fun showSummary(day: Int = openDay ?: todayIndex) {
        used(Feature.DaySummary)
        summaryDay = day
        if (openDay != day) reveal(day)
        save()
    }

    /** The summary is back beside the days, as it was left. */
    fun restoreSummary() {
        if (summaryDay == null) summaryDay = openDay ?: todayIndex
    }

    fun closeSummary() {
        summaryDay = null
    }

    fun moveSummary(direction: Int) {
        reveal((summaryDay ?: return) + direction)
        save()
    }

    /** A day was picked. Hovering doesn't pick one, or the way to the summary would change what it shows. */
    fun summaryFollows(day: Int) {
        if (summaryDay != null) summaryDay = day
    }

    // MARK: a pointer over the days

    /** A pointer hovers over the days. */
    protected var hovering = false
    /** What hovering did while an event's details showed: the last of it counts once they close. */
    protected var held: (() -> Unit)? = null
    /** Seconds until a pointer that went away closes its day; 0 while none is leaving. */
    private var leaving = 0.0

    /** The pointer went away. Pens drop out for a few frames, also right before and after they touch. */
    fun pointerGone() {
        forgetPointer()
        if (selected != null) {
            held = { pointerGone() }
            return
        }
        if (hovering && leaving == 0.0) leaving = LEAVE_AFTER
        nudge()
    }

    /** Where the pointer is no longer decides which day is open, until it moves. */
    protected open fun forgetPointer() {}

    protected fun pointerStays() {
        leaving = 0.0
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
        if (hovered) return pointerGone()
        dropPointer()
        save()
    }

    fun penSeen() = used(Feature.PenHover)

    /** Fingers take over from a pointer. */
    protected fun dropPointer() {
        forgetPointer()
        hovering = false
        leaving = 0.0
    }

    /** Counts down to the end of a hover; true while it does. */
    protected fun leave(dt: Double): Boolean {
        if (leaving <= 0) return false
        leaving -= dt
        if (leaving > 0) return true
        leaving = 0.0
        hovering = false
        val read = summaryDay // the day to come back to
        when {
            read != null && read != openDay -> reveal(read)
            read == null && openDay != null -> close()
            else -> return false
        }
        save()
        return false
    }

    /** What Esc does; false when nothing was open. */
    fun closeOne(): Boolean {
        when {
            selected != null -> selected = null
            summaryDay != null -> closeSummary()
            openDay != null -> { forgetPointer(); close(); save() }
            else -> return false
        }
        return true
    }

    // MARK: agenda scrolling

    fun scrollBy(dy: Float): Boolean {
        val next = (scroll - dy).coerceIn(0f, maxScroll.coerceAtLeast(0f))
        val moved = next != scroll
        scroll = next
        return moved
    }

    // MARK: motion

    /** The time zone changed: same dates, new indices are identical because day 0 is a date. Just redraw. */
    fun refreshDay() {
        frame++
    }

    /** The canvas runs this for as long as it is on screen; it sleeps until something has to move. */
    suspend fun runMotion() {
        val signal = Channel<Unit>(Channel.CONFLATED)
        wake = { signal.trySend(Unit) }
        nudge()
        for (s in signal) {
            var last = 0L
            var moving = true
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

    /** One step; true while something still moves. */
    internal abstract fun advance(dt: Double): Boolean

    private companion object {
        const val LEAVE_AFTER = 0.15
    }
}
