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
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableLongStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.setValue
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.drawscope.drawIntoCanvas
import androidx.compose.ui.graphics.nativeCanvas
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
import com.vuhpquang.calslide.core.EventLayout
import com.vuhpquang.calslide.core.Spring
import com.vuhpquang.calslide.data.CalendarData
import com.vuhpquang.calslide.data.CalendarStore
import com.vuhpquang.calslide.data.Prefs
import com.vuhpquang.calslide.ui.theme.LocalPalette
import kotlinx.coroutines.Job
import kotlinx.coroutines.delay
import kotlinx.coroutines.launch
import java.time.Instant
import java.time.format.DateTimeFormatter
import java.time.format.FormatStyle
import kotlin.math.abs

private enum class Drag { None, Slide, Pan, Transform, Scroll, Ignore }

/** The day strip: draws the model and turns touches into slides, pans, pinches, scrolls and taps. */
@Composable
fun TimelineCanvas(model: TimelineModel, store: CalendarStore, prefs: Prefs, modifier: Modifier = Modifier) {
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
            model.setWidth(stripWidth.toDouble())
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

        // The all-day band grows and shrinks smoothly as rows come and go.
        val rows = remember { Spring(0.0) }
        val scope = rememberCoroutineScope()
        val fling = remember { arrayOfNulls<Job>(1) }

        Canvas(
            Modifier
                .fillMaxSize()
                .semantics {
                    contentDescription = describe(model, data, is24)
                    customActions = buildList {
                        add(CustomAccessibilityAction("Next day") { model.step(1); true })
                        add(CustomAccessibilityAction("Previous day") { model.step(-1); true })
                        add(CustomAccessibilityAction("Zoom in") { model.zoomBy(0.5); true })
                        add(CustomAccessibilityAction("Zoom out") { model.zoomBy(2.0); true })
                        model.openDay?.let { data.day(it) }?.let { it.allDay + it.timed }?.take(12)?.forEach { e ->
                            add(CustomAccessibilityAction("Open ${e.title}") { model.selected = e; true })
                        }
                    }
                }
                .pointerInput(model, renderer, gutter) {
                    awaitEachGesture {
                        val down = awaitFirstDown(requireUnconsumed = false)
                        fling[0]?.cancel()
                        val startX = down.position.x / d - gutter
                        val startY = down.position.y / d
                        val onHeader = startY < renderer.headerDp
                        val slop = viewConfiguration.touchSlop
                        val velocity = VelocityTracker()
                        velocity.addPosition(down.uptimeMillis, down.position)
                        var drag = Drag.None
                        var last = down
                        while (true) {
                            val event = awaitPointerEvent()
                            val pressed = event.changes.filter { it.pressed }
                            if (pressed.isEmpty()) break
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
                                    if (abs(dx) > slop && abs(dx) >= abs(dy) * 0.8f) {
                                        if (onHeader) {
                                            drag = Drag.Pan
                                            model.beginMove()
                                        } else {
                                            drag = Drag.Slide
                                            model.beginSlide(startX.toDouble())
                                            model.slide((change.position.x / d - gutter).toDouble())
                                        }
                                        change.consume()
                                    } else if (abs(dy) > slop) {
                                        drag = if (!onHeader && model.maxScroll > 0) Drag.Scroll else Drag.Ignore
                                    }
                                }
                                Drag.Slide -> {
                                    model.slide((change.position.x / d - gutter).toDouble())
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
                            Drag.None -> tap(model, renderer, startX, startY, onHeader)
                            Drag.Ignore -> {}
                        }
                    }
                },
        ) {
            model.frame // redraw on every step of the motion
            val columns = model.columns()
            if (columns.isEmpty() || size.width <= 0f) return@Canvas
            val span = model.span
            val bars = EventLayout.allDayRows(data.allDay(span.visibleDays), span.visibleDays, data.indexer)
            val wanted = bars.maxOfOrNull { it.row + 1 }?.coerceAtMost(Metrics.ALL_DAY_MAX) ?: 0
            rows.target = wanted.toDouble()
            if (rows.value == 0.0 || model.reduceMotion) rows.snap(rows.target)
            if (!rows.settled) {
                rows.step(1.0 / 60, 18.0)
                model.nudge()
            }
            val state = FrameState(
                data, columns, span, model.openDay, model.focusDay, model.openProgress, model.scroll, model.todayIndex, now,
                prefs.timeSlots, prefs.hours, prefs.workingTime, prefs.shadeDaysOff, prefs.shadeOffHours, bottomInset,
            )
            drawIntoCanvas { renderer.draw(it.nativeCanvas, state, size.width, size.height, rows.value.toFloat()) }
            model.maxScroll = renderer.maxScroll
        }
    }
}

private fun tap(model: TimelineModel, renderer: TimelineRenderer, x: Float, y: Float, onHeader: Boolean) {
    if (x < 0) return
    val day = com.vuhpquang.calslide.core.ColumnLayout.columnAt(model.columns(), x.toDouble())?.day ?: return
    val hit = if (onHeader) null else renderer.hits.lastOrNull { it.contains(x, y) }
    when {
        hit != null -> model.selected = hit.event
        day == model.openDay -> model.close()
        else -> model.open(day)
    }
    model.save()
}

/** What TalkBack reads: the open day and its events, or the span. */
private fun describe(model: TimelineModel, data: CalendarData, is24: Boolean): String {
    val day = model.openDay ?: return "Calendar timeline. No day open."
    val date = data.indexer.date(day).format(DateTimeFormatter.ofLocalizedDate(FormatStyle.FULL))
    val events = data.day(day) ?: return "$date. No events."
    val time = DateTimeFormatter.ofPattern(if (is24) "HH:mm" else "h:mm a")
    val lines = events.allDay.map { "All day, ${it.title}" } +
        events.timed.map { "${time.format(Instant.ofEpochMilli(it.start).atZone(data.indexer.zone))}, ${it.title}" }
    return "$date. ${lines.joinToString(". ")}"
}
