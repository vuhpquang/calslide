package com.vuhpquang.calslide.timeline

import android.text.format.DateFormat
import androidx.compose.animation.core.AnimationState
import androidx.compose.animation.core.animateDecay
import androidx.compose.animation.core.exponentialDecay
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.LongState
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableLongStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Modifier
import androidx.compose.ui.geometry.Rect
import androidx.compose.ui.input.pointer.AwaitPointerEventScope
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.semantics.CustomAccessibilityAction
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.customActions
import androidx.compose.ui.semantics.semantics
import com.vuhpquang.calslide.core.CalEvent
import com.vuhpquang.calslide.core.Highlight
import com.vuhpquang.calslide.core.HighlightIndex
import com.vuhpquang.calslide.data.CalendarData
import com.vuhpquang.calslide.data.HighlightBook
import kotlinx.coroutines.delay
import java.time.Instant
import java.time.format.DateTimeFormatter
import java.time.format.FormatStyle

/** Where what a popover is about was last drawn, in dp from the canvas's top left. */
class Spots {
    /** The event whose details show: its height, its day's width. */
    var event by mutableStateOf<Rect?>(null)
        internal set
    /** The line of the summary beside the days whose event shows, in dp from that column's top left. */
    var line by mutableStateOf<Rect?>(null)
    /** The highlight being edited, as it was when its editor opened: the editor stays put while its days change. */
    var highlight by mutableStateOf<Rect?>(null)
        internal set
}

/** The time, once a minute. */
@Composable
internal fun rememberNow(): LongState {
    val now = remember { mutableLongStateOf(System.currentTimeMillis()) }
    LaunchedEffect(Unit) {
        while (true) {
            now.longValue = System.currentTimeMillis()
            delay(60_000 - now.longValue % 60_000 + 50)
        }
    }
    return now
}

// MARK: touch

/** A day, and what on it was touched: an event, a highlight's label or the summary button. */
internal class Target(val day: Int, val event: CalEvent? = null, val highlight: Highlight? = null, val summary: Boolean = false)

internal fun tap(model: DayModel, highlights: HighlightBook, target: Target?, hovered: Boolean, short: Boolean) {
    if (target == null) return
    when {
        target.event != null -> model.selected = target.event
        target.highlight != null -> if (short) highlights.edit(target.highlight) else return
        target.summary && short -> model.showSummary(target.day)
        // The pointer already opened this day and closes it by leaving; a press says whose summary to show.
        hovered && short -> model.summaryFollows(target.day)
        !short -> return
        target.day == model.openDay -> model.close()
        else -> model.open(target.day)
    }
    model.save()
}

/** The agenda goes on after the finger, at [velocity] dp per second. */
internal suspend fun DayModel.fling(velocity: Float) {
    var at = 0f
    AnimationState(0f, velocity).animateDecay(exponentialDecay(frictionMultiplier = 1.4f)) {
        if (!scrollBy(value - at) && value != at) cancelAnimation()
        at = value
    }
}

internal suspend fun AwaitPointerEventScope.ignoreUntilUp() {
    while (true) {
        val event = awaitPointerEvent()
        event.changes.forEach { it.consume() }
        if (event.changes.none { it.pressed }) return
    }
}

/** dp per wheel notch and the pause that ends a scroll, both the Mac's. */
internal const val WHEEL_LINE = 40f
internal const val SCROLL_REST = 300L
internal const val WHEEL_EXIT = 100L

// MARK: TalkBack

/** The canvas as one element: the open day read out, and everything a finger can do as actions. */
@Composable
internal fun Modifier.daySemantics(
    name: String, model: DayModel, data: CalendarData, marks: HighlightIndex, highlights: HighlightBook, more: MutableList<CustomAccessibilityAction>.() -> Unit,
): Modifier {
    val is24 = DateFormat.is24HourFormat(LocalContext.current)
    return semantics {
        contentDescription = describe(model, name, data, marks, is24)
        customActions = buildList {
            add(CustomAccessibilityAction("Next day") { model.step(1); true })
            add(CustomAccessibilityAction("Previous day") { model.step(-1); true })
            add(CustomAccessibilityAction("Day summary") { model.showSummary(); true })
            add(CustomAccessibilityAction("Highlight day") { highlights.create(data.indexer.date(model.openDay ?: model.todayIndex)); true })
            model.openDay?.let(marks::on)?.forEach { h ->
                add(CustomAccessibilityAction(if (h.label.isEmpty()) "Edit highlight" else "Edit highlight ${h.label}") { highlights.edit(h); true })
            }
            more()
            model.openDay?.let { data.day(it) }?.let { it.allDay + it.timed }?.take(12)?.forEach { e ->
                add(CustomAccessibilityAction("Open ${e.title}") { model.selected = e; true })
            }
        }
    }
}

/** What TalkBack reads: the open day and its events, or the span. */
private fun describe(model: DayModel, name: String, data: CalendarData, marks: HighlightIndex, is24: Boolean): String {
    val day = model.openDay ?: return "$name. No day open."
    val date = data.indexer.date(day).format(DateTimeFormatter.ofLocalizedDate(FormatStyle.FULL))
    val labels = marks.on(day).map { it.label }.filter { it.isNotEmpty() }
    val events = data.day(day) ?: return (listOf(date) + labels + "No events").joinToString(". ")
    val time = DateTimeFormatter.ofPattern(if (is24) "HH:mm" else "h:mm a")
    val lines = events.allDay.map { "All day, ${it.title}" } +
        events.timed.map { "${time.format(Instant.ofEpochMilli(it.start).atZone(data.indexer.zone))}, ${it.title}" }
    return (listOf(date) + labels + lines).joinToString(". ")
}
