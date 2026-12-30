package com.vuhpquang.calslide.timeline

import android.text.format.DateFormat
import android.view.HapticFeedbackConstants
import androidx.compose.animation.core.AnimationState
import androidx.compose.animation.core.animateDecay
import androidx.compose.animation.core.exponentialDecay
import androidx.compose.foundation.Canvas
import androidx.compose.foundation.gestures.awaitEachGesture
import androidx.compose.foundation.gestures.awaitFirstDown
import androidx.compose.foundation.gestures.calculateCentroid
import androidx.compose.foundation.gestures.calculatePan
import androidx.compose.foundation.gestures.calculateZoom
import androidx.compose.foundation.layout.BoxWithConstraints
import androidx.compose.foundation.layout.WindowInsets
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.navigationBars
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.SideEffect
import androidx.compose.runtime.collectAsState
import androidx.compose.runtime.derivedStateOf
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableLongStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.setValue
import androidx.compose.ui.Modifier
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.geometry.Rect
import androidx.compose.ui.graphics.drawscope.drawIntoCanvas
import androidx.compose.ui.graphics.nativeCanvas
import androidx.compose.ui.input.pointer.AwaitPointerEventScope
import androidx.compose.ui.input.pointer.PointerEventType
import androidx.compose.ui.input.pointer.PointerInputScope
import androidx.compose.ui.input.pointer.PointerType
import androidx.compose.ui.input.pointer.isShiftPressed
import androidx.compose.ui.input.pointer.pointerInput
import androidx.compose.ui.input.pointer.util.VelocityTracker
import androidx.compose.ui.platform.LocalConfiguration
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.platform.LocalView
import androidx.compose.ui.semantics.CustomAccessibilityAction
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.customActions
import androidx.compose.ui.semantics.semantics
import com.vuhpquang.calslide.core.CalEvent
import com.vuhpquang.calslide.core.ColumnLayout
import com.vuhpquang.calslide.core.EventLayout
import com.vuhpquang.calslide.core.Highlight
import com.vuhpquang.calslide.core.HighlightIndex
import com.vuhpquang.calslide.core.PalmGuard
import com.vuhpquang.calslide.core.SlideTouch
import com.vuhpquang.calslide.core.Spring
import com.vuhpquang.calslide.data.CalendarData
import com.vuhpquang.calslide.data.CalendarStore
import com.vuhpquang.calslide.data.HighlightBook
import com.vuhpquang.calslide.data.Prefs
import com.vuhpquang.calslide.ui.theme.LocalPalette
import kotlinx.coroutines.Job
import kotlinx.coroutines.coroutineScope
import kotlinx.coroutines.delay
import kotlinx.coroutines.launch
import java.time.Instant
import java.time.format.DateTimeFormatter
import java.time.format.FormatStyle
import kotlin.math.abs

private enum class Drag { None, Slide, Follow, Pan, Transform, Scroll, Ignore }

/** Where what a popover is about was last drawn, in dp from the canvas's top left. */
class Spots {
    /** The event whose details show: its height, its day's width. */
    var event by mutableStateOf<Rect?>(null)
        internal set
    /** The highlight being edited, as it was when its editor opened: the editor stays put while its days change. */
    var highlight by mutableStateOf<Rect?>(null)
        internal set
}

/**
 * The day strip: draws the model and turns touches into slides, pans, pinches, scrolls and taps, a hovering pen or
 * mouse into the open day, and the wheel into zooms and pans. [wide] goes by the window, not by what the calendars
 * beside it leave.
 */
@Composable
fun TimelineCanvas(
    model: TimelineModel, store: CalendarStore, prefs: Prefs, highlights: HighlightBook, wide: Boolean, palm: PalmGuard, spots: Spots, modifier: Modifier = Modifier,
) {
    BoxWithConstraints(modifier) {
        val density = LocalDensity.current
        val d = density.density
        val palette = LocalPalette.current
        val context = LocalContext.current
        val view = LocalView.current
        val locale = LocalConfiguration.current.locales[0]
        val is24 = DateFormat.is24HourFormat(context)
        val renderer = remember(d, density.fontScale, palette, locale, is24) { TimelineRenderer(d, density.fontScale, palette, locale, is24) }
        val data by store.data.collectAsState()
        val bottomInset = WindowInsets.navigationBars.getBottom(density).toFloat()
        val gutter = if (prefs.timeSlots) renderer.gutterDp else 0f
        val stripWidth = maxWidth.value - gutter
        SideEffect {
            model.setWidth(stripWidth.toDouble(), wide)
            model.onDayTick = { view.performHapticFeedback(HapticFeedbackConstants.SEGMENT_FREQUENT_TICK) }
        }
        var now by remember { mutableLongStateOf(System.currentTimeMillis()) }
        LaunchedEffect(Unit) {
            while (true) {
                now = System.currentTimeMillis()
                delay(60_000 - now % 60_000 + 50)
            }
        }
        LaunchedEffect(model) { model.runMotion() }

        val marks by remember(data.indexer) { derivedStateOf { HighlightIndex(highlights.shown, data.indexer) } }
        LaunchedEffect(highlights.draft?.id, maxWidth) { spots.highlight = null }

        // The bands under the header grow and shrink smoothly as rows come and go.
        val rows = remember { Spring(0.0) }
        val pillRows = remember { Spring(0.0) }
        val scope = rememberCoroutineScope()
        val fling = remember { arrayOfNulls<Job>(1) }

        Canvas(
            Modifier
                .fillMaxSize()
                .semantics {
                    contentDescription = describe(model, data, marks, is24)
                    customActions = buildList {
                        add(CustomAccessibilityAction("Next day") { model.step(1); true })
                        add(CustomAccessibilityAction("Previous day") { model.step(-1); true })
                        add(CustomAccessibilityAction("Day summary") { model.showSummary(); true })
                        add(CustomAccessibilityAction("Highlight day") { highlights.create(data.indexer.date(model.openDay ?: model.todayIndex)); true })
                        model.openDay?.let(marks::on)?.forEach { h ->
                            add(CustomAccessibilityAction(if (h.label.isEmpty()) "Edit highlight" else "Edit highlight ${h.label}") { highlights.edit(h); true })
                        }
                        add(CustomAccessibilityAction("Zoom in") { model.zoomBy(0.5); true })
                        add(CustomAccessibilityAction("Zoom out") { model.zoomBy(2.0); true })
                        model.openDay?.let { data.day(it) }?.let { it.allDay + it.timed }?.take(12)?.forEach { e ->
                            add(CustomAccessibilityAction("Open ${e.title}") { model.selected = e; true })
                        }
                    }
                }
                .pointerInput(model, renderer, gutter) { pointer(model, renderer, d, gutter) }
                .pointerInput(model, renderer, gutter) {
                    awaitEachGesture {
                        val down = awaitFirstDown(requireUnconsumed = false)
                        // A pen or a mouse; everything else is a finger.
                        val precise = down.type != PointerType.Touch
                        if (!precise && palm.ignoresTouch(down.uptimeMillis)) {
                            ignoreUntilUp()
                            return@awaitEachGesture
                        }
                        val hovered = precise && model.pointerDown()
                        fling[0]?.cancel()
                        val startX = down.position.x / d - gutter
                        val startY = down.position.y / d
                        val onHeader = startY < renderer.headerDp
                        // What the finger came down on: by the time it lifts, a day that was still opening has moved the others.
                        val target = target(model, renderer, startX, startY, onHeader)
                        val slop = viewConfiguration.touchSlop
                        val velocity = VelocityTracker()
                        velocity.addPosition(down.uptimeMillis, down.position)
                        var drag = Drag.None
                        var last = down
                        var lifted = down.uptimeMillis
                        while (true) {
                            val event = awaitPointerEvent()
                            lifted = event.changes.first().uptimeMillis
                            // The palm beside a pen is no second finger, and a palm that came first stops counting.
                            val pressed = event.changes.filter { it.pressed && (it.type != PointerType.Touch) == precise }
                            if (pressed.isEmpty()) break
                            if (!precise && palm.ignoresTouch(pressed.first().uptimeMillis)) {
                                when (drag) {
                                    Drag.Slide -> model.endSlide()
                                    Drag.Pan, Drag.Transform -> model.endMove(0.0)
                                    else -> {}
                                }
                                drag = Drag.Ignore
                                ignoreUntilUp()
                                break
                            }
                            if (pressed.size >= 2 && drag != Drag.Transform) {
                                if (drag == Drag.Slide) model.endSlide()
                                drag = Drag.Transform
                                model.beginMove()
                                velocity.resetTracking()
                                event.changes.forEach { it.consume() }
                                continue
                            }
                            val change = event.changes.firstOrNull { it.id == last.id } ?: pressed.first()
                            if (drag != Drag.Transform) velocity.addPosition(change.uptimeMillis, change.position)
                            when (drag) {
                                Drag.None -> {
                                    val dx = change.position.x - down.position.x
                                    val dy = change.position.y - down.position.y
                                    fun leavesTap(by: Float) =
                                        if (precise) abs(by) > slop else SlideTouch.leavesTap(abs(by), slop, change.uptimeMillis - down.uptimeMillis)
                                    if (leavesTap(dx) && abs(dx) >= abs(dy) * 0.8f) {
                                        if (onHeader) {
                                            drag = Drag.Pan
                                            model.beginMove()
                                        } else if (precise) {
                                            drag = Drag.Follow
                                            model.hover((change.position.x / d - gutter).toDouble())
                                        } else {
                                            drag = Drag.Slide
                                            model.beginSlide((change.position.x / d - gutter).toDouble())
                                        }
                                        change.consume()
                                    } else if (leavesTap(dy)) {
                                        drag = if (!onHeader && model.maxScroll > 0) Drag.Scroll else Drag.Ignore
                                    }
                                }
                                Drag.Slide -> {
                                    model.slide((change.position.x / d - gutter).toDouble())
                                    change.consume()
                                }
                                Drag.Follow -> {
                                    model.hover((change.position.x / d - gutter).toDouble())
                                    change.consume()
                                }
                                Drag.Pan -> {
                                    model.move(0.0, ((change.position.x - last.position.x) / d).toDouble(), 1.0)
                                    change.consume()
                                }
                                Drag.Transform -> {
                                    if (pressed.size >= 2) {
                                        val centroid = event.calculateCentroid(useCurrent = true).x / d - gutter
                                        model.move(centroid.toDouble(), (event.calculatePan().x / d).toDouble(), event.calculateZoom().toDouble())
                                        event.changes.forEach { it.consume() }
                                    }
                                }
                                Drag.Scroll -> {
                                    model.scrollBy((change.position.y - last.position.y) / d)
                                    change.consume()
                                }
                                Drag.Ignore -> {}
                            }
                            last = change
                        }
                        when (drag) {
                            Drag.Slide -> model.endSlide()
                            Drag.Pan -> model.endMove((velocity.calculateVelocity().x / d).toDouble())
                            Drag.Transform -> model.endMove(0.0)
                            Drag.Scroll -> {
                                val v = velocity.calculateVelocity().y / d
                                fling[0] = scope.launch {
                                    var at = 0f
                                    AnimationState(0f, v).animateDecay(exponentialDecay(frictionMultiplier = 1.4f)) {
                                        if (!model.scrollBy(value - at) && value != at) cancelAnimation()
                                        at = value
                                    }
                                }
                            }
                            // A finger that rested on the glass picks nothing: only a short touch chooses a day.
                            Drag.None -> tap(model, highlights, target, hovered, short = precise || lifted - down.uptimeMillis < viewConfiguration.longPressTimeoutMillis)
                            Drag.Follow, Drag.Ignore -> {}
                        }
                        if (precise) model.pointerUp(hovered)
                    }
                },
        ) {
            model.frame // redraw on every step of the motion
            val columns = model.columns()
            if (columns.isEmpty() || size.width <= 0f) return@Canvas
            val span = model.span
            val bars = EventLayout.allDayRows(data.allDay(span.visibleDays), span.visibleDays, data.indexer)
            val wanted = bars.maxOfOrNull { it.row + 1 }?.coerceAtMost(Metrics.ALL_DAY_MAX) ?: 0
            for ((band, count) in listOf(rows to wanted, pillRows to marks.rows(span.visibleDays).count)) {
                band.target = count.toDouble()
                if (band.value == 0.0 || model.reduceMotion) band.snap(band.target)
                if (!band.settled) {
                    band.step(1.0 / 60, 18.0)
                    model.nudge()
                }
            }
            val state = FrameState(
                data, marks, columns, span, model.openDay, model.focusDay, model.openProgress, model.scroll, model.todayIndex, now,
                prefs.timeSlots, prefs.hours, prefs.workingTime, prefs.shadeDaysOff, prefs.shadeOffHours, bottomInset,
            )
            drawIntoCanvas { renderer.draw(it.nativeCanvas, state, size.width, size.height, pillRows.value.toFloat(), rows.value.toFloat()) }
            model.maxScroll = renderer.maxScroll
            model.selected?.let { e ->
                val hit = renderer.hits.lastOrNull { it.event.id == e.id && it.event.start == e.start }
                if (hit != null) {
                    val day = columns.firstOrNull { it.day == model.openDay && it.x < hit.right && it.right > hit.left }
                    spots.event = Rect(gutter + (day?.x?.toFloat() ?: hit.left), hit.top, gutter + (day?.right?.toFloat() ?: hit.right), hit.bottom)
                }
            }
            val draft = highlights.draft
            if (draft != null && spots.highlight == null) {
                val pill = renderer.pills.firstOrNull { it.highlight.id == draft.id }
                val day = columns.firstOrNull { it.day in draft.dayRange(data.indexer) }
                val header = renderer.headerDp
                spots.highlight = when {
                    pill != null -> Rect(gutter + pill.left.coerceAtLeast(0f), pill.top, gutter + pill.right.coerceAtMost(stripWidth), pill.bottom)
                    day != null -> Rect(gutter + day.x.toFloat(), 0f, gutter + day.right.toFloat(), header)
                    else -> Rect(gutter, 0f, gutter + stripWidth, header)
                }
            }
        }
    }
}

/** A pen or mouse that isn't pressed, the wheel, and a trackpad's two fingers. */
private suspend fun PointerInputScope.pointer(model: TimelineModel, renderer: TimelineRenderer, d: Float, gutter: Float) = coroutineScope {
    var rest: Job? = null
    /** The axis a two-finger scroll began along; it keeps it until the fingers lift. */
    var zooms: Boolean? = null
    var wheelAt = Long.MIN_VALUE / 2
    fun settleSoon() {
        rest?.cancel()
        rest = launch {
            delay(SCROLL_REST)
            model.settleScroll()
        }
    }
    awaitPointerEventScope {
        while (true) {
            val event = awaitPointerEvent()
            val change = event.changes.firstOrNull { it.type != PointerType.Touch } ?: continue
            val x = (change.position.x / d - gutter).toDouble()
            when (event.type) {
                PointerEventType.Enter, PointerEventType.Move -> if (!change.pressed) {
                    if (event.type == PointerEventType.Enter && change.type == PointerType.Stylus) model.penSeen()
                    model.hover(x)
                }
                // Android ends the hover around every notch of a wheel, with the mouse where it was.
                PointerEventType.Exit -> if (!change.pressed && change.uptimeMillis - wheelAt > WHEEL_EXIT) model.hover(null)
                PointerEventType.Scroll -> {
                    wheelAt = change.uptimeMillis
                    model.hover(x)
                    var dx = change.scrollDelta.x * WHEEL_LINE
                    var dy = change.scrollDelta.y * WHEEL_LINE
                    if (event.keyboardModifiers.isShiftPressed && dx == 0f) {
                        dx = dy
                        dy = 0f
                    }
                    if (abs(dx) > abs(dy)) model.scrollDays(dx.toDouble()) else if (!scrollsAgenda(model, x, change.position.y / d, renderer, dy)) model.scrollZoom(dy.toDouble(), x)
                    change.consume()
                    settleSoon()
                }
                PointerEventType.PanStart -> zooms = null
                PointerEventType.PanMove -> {
                    val pan = change.panOffset / d
                    if (zooms == null && pan != Offset.Zero) zooms = abs(pan.y) >= abs(pan.x)
                    when (zooms) {
                        true -> if (!scrollsAgenda(model, x, change.position.y / d, renderer, pan.y)) model.scrollZoom(pan.y.toDouble(), x)
                        false -> model.scrollDays(pan.x.toDouble())
                        null -> {}
                    }
                    change.consume()
                    settleSoon()
                }
                PointerEventType.ScaleChange -> {
                    if (change.scaleFactor > 0) model.pinch(change.scaleFactor.toDouble(), x)
                    change.consume()
                    settleSoon()
                }
            }
        }
    }
}

/** Over an open day with more events than fit, scrolling up and down reads on instead of zooming. */
private fun scrollsAgenda(model: TimelineModel, x: Double, y: Float, renderer: TimelineRenderer, dy: Float): Boolean {
    if (model.maxScroll <= 0 || y < renderer.headerDp) return false
    if (ColumnLayout.columnAt(model.columns(), x)?.day != model.openDay) return false
    model.scrollBy(-dy)
    return true
}

private suspend fun AwaitPointerEventScope.ignoreUntilUp() {
    while (true) {
        val event = awaitPointerEvent()
        event.changes.forEach { it.consume() }
        if (event.changes.none { it.pressed }) return
    }
}

/** dp per wheel notch and the pause that ends a scroll, both the Mac's. */
private const val WHEEL_LINE = 40f
private const val SCROLL_REST = 300L
private const val WHEEL_EXIT = 100L

/** A day, and what on it was touched: an event, a highlight's label or the summary button. */
private class Target(val day: Int, val event: CalEvent? = null, val highlight: Highlight? = null, val summary: Boolean = false)

/** Events count on the open day only; anywhere else, all-day bars too, a touch means the day. A label counts wherever it can be read. */
private fun target(model: TimelineModel, renderer: TimelineRenderer, x: Float, y: Float, onHeader: Boolean): Target? {
    if (x < 0) return null
    val day = ColumnLayout.columnAt(model.columns(), x.toDouble())?.day ?: return null
    if (day == model.openDay && renderer.summaryButton?.contains(x, y) == true) return Target(day, summary = true)
    renderer.pills.firstOrNull { it.contains(x, y) }?.let { return Target(day, highlight = it.highlight) }
    val event = if (onHeader || day != model.openDay) null else renderer.hits.lastOrNull { it.contains(x, y) }?.event
    return Target(day, event)
}

private fun tap(model: TimelineModel, highlights: HighlightBook, target: Target?, hovered: Boolean, short: Boolean) {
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

/** What TalkBack reads: the open day and its events, or the span. */
private fun describe(model: TimelineModel, data: CalendarData, marks: HighlightIndex, is24: Boolean): String {
    val day = model.openDay ?: return "Calendar timeline. No day open."
    val date = data.indexer.date(day).format(DateTimeFormatter.ofLocalizedDate(FormatStyle.FULL))
    val labels = marks.on(day).map { it.label }.filter { it.isNotEmpty() }
    val events = data.day(day) ?: return (listOf(date) + labels + "No events").joinToString(". ")
    val time = DateTimeFormatter.ofPattern(if (is24) "HH:mm" else "h:mm a")
    val lines = events.allDay.map { "All day, ${it.title}" } +
        events.timed.map { "${time.format(Instant.ofEpochMilli(it.start).atZone(data.indexer.zone))}, ${it.title}" }
    return (listOf(date) + labels + lines).joinToString(". ")
}
