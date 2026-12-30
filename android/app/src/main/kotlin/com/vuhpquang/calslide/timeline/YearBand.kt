package com.vuhpquang.calslide.timeline

import androidx.compose.foundation.Canvas
import androidx.compose.foundation.gestures.awaitEachGesture
import androidx.compose.foundation.gestures.awaitFirstDown
import androidx.compose.foundation.gestures.drag
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.systemGestureExclusion
import androidx.compose.runtime.Composable
import androidx.compose.runtime.collectAsState
import androidx.compose.runtime.getValue
import androidx.compose.runtime.remember
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.drawWithCache
import androidx.compose.ui.geometry.CornerRadius
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.geometry.Size
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.drawscope.Stroke
import androidx.compose.ui.input.pointer.PointerType
import androidx.compose.ui.input.pointer.pointerInput
import androidx.compose.ui.platform.LocalConfiguration
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.TextStyle
import androidx.compose.ui.text.drawText
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.rememberTextMeasurer
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import com.vuhpquang.calslide.core.HighlightColor
import com.vuhpquang.calslide.core.HighlightIndex
import com.vuhpquang.calslide.core.PalmGuard
import com.vuhpquang.calslide.data.CalendarStore
import com.vuhpquang.calslide.data.HighlightBook
import com.vuhpquang.calslide.ui.theme.LocalPalette
import com.vuhpquang.calslide.ui.theme.Palette
import java.time.LocalDate
import kotlin.math.floor
import kotlin.math.min

/** One bar per day of the year in view: how busy it is, all-day marks, highlights, and an outline of the visible days. */
@Composable
fun YearBand(model: DayModel, store: CalendarStore, highlights: HighlightBook, year: Int, palm: PalmGuard, modifier: Modifier = Modifier) {
    val data by store.data.collectAsState()
    val palette = LocalPalette.current
    val measurer = rememberTextMeasurer()
    val locale = LocalConfiguration.current.locales[0]
    val jan1 = remember(year, data.indexer) { data.indexer.index(LocalDate.of(year, 1, 1)) }
    val length = remember(year) { LocalDate.of(year, 1, 1).lengthOfYear() }
    val labelStyle = TextStyle(color = Color(palette.secondary), fontSize = 11.sp, fontWeight = FontWeight.Medium)

    Canvas(
        modifier
            .fillMaxWidth()
            .height(50.dp)
            .systemGestureExclusion()
            .semantics { contentDescription = "Year overview, $year" }
            .pointerInput(jan1, length) {
                fun jump(x: Float) = model.jump(jan1 + floor(x / size.width * length).toInt().coerceIn(0, length - 1))
                awaitEachGesture {
                    val down = awaitFirstDown()
                    if (down.type == PointerType.Touch && palm.ignoresTouch(down.uptimeMillis)) return@awaitEachGesture
                    jump(down.position.x)
                    down.consume()
                    drag(down.id) {
                        if (down.type != PointerType.Touch || !palm.ignoresTouch(it.uptimeMillis)) jump(it.position.x)
                        it.consume()
                    }
                    model.save()
                }
            }
            .drawWithCache {
                val step = size.width / length
                val barBottom = size.height - 7.dp.toPx()
                val barMax = 22.dp.toPx()
                val barWidth = (step * 0.68f).coerceAtLeast(1f)
                val labels = (1..12).map { m ->
                    val name = java.time.Month.of(m).getDisplayName(java.time.format.TextStyle.SHORT_STANDALONE, locale)
                    (LocalDate.of(year, m, 1).dayOfYear - 1) * step to measurer.measure(name, labelStyle, maxLines = 1, softWrap = false)
                }
                class Bar(val x: Float, val top: Float, val color: Color, val mark: Color?)
                val bars = (0 until length).map { i ->
                    val busy = min(data.busyHours(jan1 + i) / 8f, 1f)
                    val mark = data.day(jan1 + i)?.allDay?.firstOrNull()?.color
                    Bar(i * step, barBottom - busy * barMax, Color(Palette.mix(palette.accent, palette.canvas, 0.35f + 0.4f * busy)), mark?.let(::Color))
                }
                // One stretch per run of days with the same tint.
                class Stretch(val from: Float, var to: Float, val color: HighlightColor)
                val marks = HighlightIndex(highlights.shown, data.indexer)
                val stretches = ArrayList<Stretch>()
                for (i in 0 until length) {
                    val color = marks.tint(jan1 + i) ?: continue
                    val before = stretches.lastOrNull()
                    if (before?.color == color && before.to == i * step) before.to = (i + 1) * step
                    else stretches.add(Stretch(i * step, (i + 1) * step, color))
                }
                onDrawBehind {
                    for (m in stretches) {
                        val color = palette.highlight(m.color)
                        drawRect(Color(Palette.mix(color, palette.canvas, if (palette.dark) 0.3f else 0.2f)), Offset(m.from, 17.dp.toPx()), Size(m.to - m.from, 30.dp.toPx()))
                        drawRect(Color(color), Offset(m.from, 17.dp.toPx()), Size(m.to - m.from, 2.dp.toPx()))
                    }
                    for ((x, text) in labels) {
                        if (x > 0) drawLine(Color(palette.line), Offset(x, 0f), Offset(x, size.height), 1f)
                        if (text.size.width < 31 * step) drawText(text, topLeft = Offset(x + 3.dp.toPx(), 2.dp.toPx()))
                    }
                    for (b in bars) {
                        if (b.top < barBottom) drawRect(b.color, Offset(b.x, b.top), Size(barWidth, barBottom - b.top))
                        if (b.mark != null) drawRect(b.mark, Offset(b.x, barBottom + 2.dp.toPx()), Size(step + 0.5f, 2.dp.toPx()))
                    }
                    drawLine(Color(palette.line), Offset(0f, size.height), Offset(size.width, size.height), 1f)
                }
            },
    ) {
        val step = size.width / length
        val accent = Color(palette.accent)
        val today = model.todayIndex - jan1
        if (today in 0 until length) {
            val x = (today + 0.5f) * step
            drawLine(accent, Offset(x, 17.dp.toPx()), Offset(x, size.height - 2.dp.toPx()), 1.5.dp.toPx())
        }
        val pad = 1.dp.toPx()
        val left = ((model.from - jan1) * step).toFloat().coerceIn(pad, size.width - pad)
        val right = ((model.until - jan1) * step).toFloat().coerceIn(pad, size.width - pad)
        if (right - left > 1) {
            // Never thinner than a finger can see, at any zoom.
            val w = (right - left).coerceAtLeast(10.dp.toPx())
            drawRoundRect(
                accent, Offset(min(left, size.width - pad - w), 15.dp.toPx()), Size(w, size.height - 16.5.dp.toPx()),
                CornerRadius(5.dp.toPx()), Stroke(1.75.dp.toPx()),
            )
        }
    }
}
