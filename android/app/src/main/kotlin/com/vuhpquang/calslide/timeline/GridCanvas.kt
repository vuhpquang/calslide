package com.vuhpquang.calslide.timeline

import android.text.format.DateFormat
import android.view.HapticFeedbackConstants
import androidx.compose.foundation.Canvas
import androidx.compose.foundation.gestures.awaitEachGesture
import androidx.compose.foundation.gestures.awaitFirstDown
import androidx.compose.foundation.gestures.calculatePan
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
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.ui.Modifier
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.geometry.Rect
import androidx.compose.ui.graphics.drawscope.drawIntoCanvas
import androidx.compose.ui.graphics.nativeCanvas
import androidx.compose.ui.input.pointer.PointerEventType
import androidx.compose.ui.input.pointer.PointerInputScope
import androidx.compose.ui.input.pointer.PointerType
import androidx.compose.ui.input.pointer.pointerInput
import androidx.compose.ui.input.pointer.util.VelocityTracker
import androidx.compose.ui.platform.LocalConfiguration
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.platform.LocalView
import androidx.compose.ui.semantics.CustomAccessibilityAction
import com.vuhpquang.calslide.core.HighlightIndex
import com.vuhpquang.calslide.core.PalmGuard
import com.vuhpquang.calslide.core.SlideTouch
import com.vuhpquang.calslide.data.CalendarStore
import com.vuhpquang.calslide.data.HighlightBook
import com.vuhpquang.calslide.data.Prefs
import com.vuhpquang.calslide.ui.theme.LocalPalette
import kotlinx.coroutines.Job
import kotlinx.coroutines.coroutineScope
import kotlinx.coroutines.delay
import kotlinx.coroutines.launch
import kotlin.math.abs
import kotlin.math.sign

private enum class GridDrag { None, Slide, Follow, Turn, Scroll, Ignore }

/**
 * The month grid: draws the model and turns touches into slides from the open day (sideways a day, up and down a
 * week), scrolls inside the open frame, and other months under two fingers or on the weekday names. [tiles] goes by
 * the window: the days open where they are, as on the Mac.
 */
@Composable
fun GridCanvas(
    model: GridModel, store: CalendarStore, prefs: Prefs, highlights: HighlightBook, tiles: Boolean, palm: PalmGuard, spots: Spots, modifier: Modifier = Modifier,
) {
    BoxWithConstraints(modifier) {
        val density = LocalDensity.current
        val d = density.density
        val palette = LocalPalette.current
        val view = LocalView.current
        val locale = LocalConfiguration.current.locales[0]
        val is24 = DateFormat.is24HourFormat(LocalContext.current)
        val renderer = remember(d, density.fontScale, palette, locale, is24) { MonthRenderer(d, density.fontScale, palette, locale, is24) }
        val data by store.data.collectAsState()
        val bottomInset = WindowInsets.navigationBars.getBottom(density) / d
        val width = maxWidth.value
        val height = maxHeight.value - renderer.headerDp - bottomInset
        SideEffect {
            model.setSize(width.toDouble(), height.toDouble(), renderer.headerDp.toDouble(), tiles, density.fontScale.coerceAtLeast(1f).toDouble())
            model.onDayTick = { view.performHapticFeedback(HapticFeedbackConstants.SEGMENT_FREQUENT_TICK) }
        }
        LaunchedEffect(model) { model.runMotion() }
        val marks by remember(data.indexer) { derivedStateOf { HighlightIndex(highlights.shown, data.indexer) } }
        LaunchedEffect(highlights.draft?.id, maxWidth) { spots.highlight = null }
        val scope = rememberCoroutineScope()
        val fling = remember { arrayOfNulls<Job>(1) }

        Canvas(
            Modifier
                .fillMaxSize()
                .daySemantics("Month grid, ${model.title(data.indexer, locale)}", model, data, marks, highlights) {
                    add(CustomAccessibilityAction("Next month") { model.page(1); true })
                    add(CustomAccessibilityAction("Previous month") { model.page(-1); true })
                }
                .pointerInput(model) { gridPointer(model, d) }
                .pointerInput(model, renderer) {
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
                        val startX = down.position.x / d
                        val startY = down.position.y / d
                        val onHeader = startY < renderer.headerDp
                        val inFrame = model.layout().inFrame(startY.toDouble())
                        // What the finger came down on: by the time it lifts, a day that was still opening has moved the others.
                        val target = gridTarget(model, renderer, startX, startY)
                        val slop = viewConfiguration.touchSlop
                        val velocity = VelocityTracker()
                        velocity.addPosition(down.uptimeMillis, down.position)
                        var drag = GridDrag.None
                        var last = down
                        var lifted = down.uptimeMillis
                        var turned = Offset.Zero
                        while (true) {
                            val event = awaitPointerEvent()
                            lifted = event.changes.first().uptimeMillis
                            // The palm beside a pen is no second finger, and a palm that came first stops counting.
                            val pressed = event.changes.filter { it.pressed && (it.type != PointerType.Touch) == precise }
                            if (pressed.isEmpty()) break
                            if (!precise && palm.ignoresTouch(pressed.first().uptimeMillis)) {
                                if (drag == GridDrag.Slide) model.endSlide()
                                drag = GridDrag.Ignore
                                ignoreUntilUp()
                                break
                            }
                            if (pressed.size >= 2 && drag != GridDrag.Turn && drag != GridDrag.Ignore) {
                                if (drag == GridDrag.Slide) model.endSlide()
                                drag = GridDrag.Turn
                                event.changes.forEach { it.consume() }
                                continue
                            }
                            val change = event.changes.firstOrNull { it.id == last.id } ?: pressed.first()
                            velocity.addPosition(change.uptimeMillis, change.position)
                            val x = change.position.x / d
                            val y = change.position.y / d
                            when (drag) {
                                GridDrag.None -> {
                                    val dx = change.position.x - down.position.x
                                    val dy = change.position.y - down.position.y
                                    fun leavesTap(by: Float) =
                                        if (precise) abs(by) > slop else SlideTouch.leavesTap(abs(by), slop, change.uptimeMillis - down.uptimeMillis)
                                    if (leavesTap(dx) || leavesTap(dy)) {
                                        drag = when {
                                            onHeader -> GridDrag.Turn
                                            precise && tiles -> GridDrag.Follow
                                            // Up and down inside the frame reads on; everywhere else it changes the week.
                                            inFrame && abs(dy) > abs(dx) -> if (model.maxScroll > 0) GridDrag.Scroll else GridDrag.Ignore
                                            else -> GridDrag.Slide
                                        }
                                        if (drag == GridDrag.Slide) model.beginSlide(x.toDouble(), y.toDouble(), inFrame)
                                        if (drag == GridDrag.Follow) model.hover(x.toDouble(), y.toDouble())
                                        change.consume()
                                    }
                                }
                                GridDrag.Slide -> model.slide(x.toDouble(), y.toDouble())
                                GridDrag.Follow -> model.hover(x.toDouble(), y.toDouble())
                                GridDrag.Turn -> {
                                    // One month per swipe, however far it goes.
                                    turned += if (pressed.size >= 2) event.calculatePan() / d else if (onHeader) (change.position - last.position) / d else Offset.Zero
                                    val by = if (abs(turned.x) > abs(turned.y)) turned.x else turned.y
                                    if (abs(by) > TURN_AFTER) {
                                        model.page(-sign(by).toInt())
                                        drag = GridDrag.Ignore
                                    }
                                }
                                GridDrag.Scroll -> model.scrollBy((change.position.y - last.position.y) / d)
                                GridDrag.Ignore -> {}
                            }
                            if (drag != GridDrag.None) event.changes.forEach { it.consume() }
                            last = change
                        }
                        when (drag) {
                            GridDrag.Slide -> model.endSlide()
                            GridDrag.Scroll -> {
                                val v = velocity.calculateVelocity().y / d
                                fling[0] = scope.launch { model.fling(v) }
                            }
                            // A finger that rested on the glass picks nothing: only a short touch chooses a day.
                            GridDrag.None -> tap(model, highlights, target, hovered, short = precise || lifted - down.uptimeMillis < viewConfiguration.longPressTimeoutMillis)
                            GridDrag.Follow, GridDrag.Turn, GridDrag.Ignore -> {}
                        }
                        if (precise) model.pointerUp(hovered)
                    }
                },
        ) {
            model.frame // redraw on every step of the motion
            if (size.width <= 0f) return@Canvas
            val layout = model.layout()
            val state = GridState(
                data, marks, layout, tiles, model.openDay, model.focus, model.openProgress, model.turning, model.scroll, model.todayIndex,
                prefs.workingTime, prefs.shadeDaysOff, prefs.todayStyle,
            )
            drawIntoCanvas { renderer.draw(it.nativeCanvas, state, size.width, size.height) }
            model.maxScroll = renderer.maxScroll
            model.selected?.let { e ->
                val hit = renderer.hits.lastOrNull { it.event.id == e.id && it.event.start == e.start }
                if (hit != null) spots.event = Rect(hit.left, hit.top, hit.right, hit.bottom)
            }
            val draft = highlights.draft
            if (draft != null && spots.highlight == null) {
                val pill = renderer.pills.firstOrNull { it.highlight.id == draft.id }
                val at = draft.dayRange(data.indexer).firstNotNullOfOrNull(layout.grid::position)
                spots.highlight = when {
                    pill != null -> Rect(pill.left, pill.top, pill.right, pill.bottom)
                    at != null -> layout.columns[at.col].let { c -> layout.rows[at.row].let { r -> Rect(c.x.toFloat(), r.y.toFloat(), c.right.toFloat(), r.bottom.toFloat()) } }
                    else -> Rect(0f, 0f, width, renderer.headerDp)
                }
            }
        }
    }
}

/** dp two fingers move before the month turns. */
private const val TURN_AFTER = 48f

/** Events and the summary button count on the open day; anywhere else a touch means the day. */
private fun gridTarget(model: GridModel, renderer: MonthRenderer, x: Float, y: Float): Target? {
    val layout = model.layout()
    val open = model.openDay
    val day = layout.dayAt(x.toDouble(), y.toDouble()) ?: open?.takeIf { layout.inFrame(y.toDouble()) } ?: return null
    if (day == open && renderer.summaryButton?.contains(x, y) == true) return Target(day, summary = true)
    renderer.pills.firstOrNull { it.contains(x, y) }?.let { return Target(day, highlight = it.highlight) }
    val event = if (day != open) null else renderer.hits.lastOrNull { it.contains(x, y) }?.event
    // The frame's empty parts are no day to close.
    if (event == null && layout.inFrame(y.toDouble())) return null
    return Target(day, event)
}

/** A pen or mouse that isn't pressed, the wheel, and a trackpad's two fingers. */
private suspend fun PointerInputScope.gridPointer(model: GridModel, d: Float) = coroutineScope {
    var rest: Job? = null
    var wheelAt = Long.MIN_VALUE / 2
    fun settleSoon() {
        rest?.cancel()
        rest = launch {
            delay(SCROLL_REST)
            model.settleScroll()
        }
    }
    /** Over the frame it reads on; elsewhere it turns months. */
    fun scroll(dx: Float, dy: Float, y: Float, per: Double) {
        if (abs(dy) >= abs(dx) && model.maxScroll > 0 && model.layout().inFrame(y.toDouble())) model.scrollBy(-dy)
        else model.scrollMonths((if (abs(dx) > abs(dy)) dx else dy).toDouble(), per)
    }
    awaitPointerEventScope {
        while (true) {
            val event = awaitPointerEvent()
            val change = event.changes.firstOrNull { it.type != PointerType.Touch } ?: continue
            val x = change.position.x / d
            val y = change.position.y / d
            when (event.type) {
                PointerEventType.Enter, PointerEventType.Move -> if (!change.pressed) {
                    if (event.type == PointerEventType.Enter && change.type == PointerType.Stylus) model.penSeen()
                    model.hover(x.toDouble(), y.toDouble())
                }
                // Android ends the hover around every notch of a wheel, with the mouse where it was.
                PointerEventType.Exit -> if (!change.pressed && change.uptimeMillis - wheelAt > WHEEL_EXIT) model.pointerGone()
                PointerEventType.Scroll -> {
                    wheelAt = change.uptimeMillis
                    scroll(change.scrollDelta.x * WHEEL_LINE, change.scrollDelta.y * WHEEL_LINE, y, per = WHEEL_LINE.toDouble())
                    change.consume()
                    settleSoon()
                }
                PointerEventType.PanMove -> {
                    scroll(change.panOffset.x / d, change.panOffset.y / d, y, per = PAN_PER_MONTH)
                    change.consume()
                    settleSoon()
                }
            }
        }
    }
}

private const val PAN_PER_MONTH = 120.0
