package com.vuhpquang.calslide

import android.graphics.Bitmap
import android.graphics.Canvas
import androidx.test.platform.app.InstrumentationRegistry
import com.vuhpquang.calslide.core.AccentPreset
import com.vuhpquang.calslide.core.ColumnLayout
import com.vuhpquang.calslide.core.DayIndexer
import com.vuhpquang.calslide.core.GridLayout
import com.vuhpquang.calslide.core.HighlightIndex
import com.vuhpquang.calslide.core.HourRange
import com.vuhpquang.calslide.core.MonthGrid
import com.vuhpquang.calslide.core.SlideStyle
import com.vuhpquang.calslide.core.TileFocus
import com.vuhpquang.calslide.core.TimeSpan
import com.vuhpquang.calslide.core.TodayStyle
import com.vuhpquang.calslide.core.WidgetDays
import com.vuhpquang.calslide.core.WorkingTime
import com.vuhpquang.calslide.data.CalendarData
import com.vuhpquang.calslide.data.Prefs
import com.vuhpquang.calslide.timeline.FrameState
import com.vuhpquang.calslide.timeline.GridState
import com.vuhpquang.calslide.timeline.MonthRenderer
import com.vuhpquang.calslide.timeline.TimelineRenderer
import com.vuhpquang.calslide.ui.theme.Palette
import com.vuhpquang.calslide.widget.WidgetContent
import com.vuhpquang.calslide.widget.WidgetPainter
import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Test
import java.time.DayOfWeek
import java.time.LocalDate
import java.time.ZoneId
import java.util.Locale

/** Each of today's three marks can be left out, wherever a day is drawn. Drawn off screen, without events. */
class TodayStyleTest {
    private val density = 2f
    private val indexer = DayIndexer(ZoneId.of("Asia/Ho_Chi_Minh"))
    /** A Wednesday, in the middle of its month. */
    private val today = indexer.index(LocalDate.of(2026, 12, 16))
    private val data = CalendarData(1, indexer, emptyList(), emptySet(), emptyMap())
    private val marks = HighlightIndex(emptyList(), indexer)
    private val palettes = listOf(false, true).map { Palette.of(it, AccentPreset.Teal, 0) }
    private val styles = listOf(true, false).flatMap { a -> listOf(true, false).flatMap { b -> listOf(true, false).map { c -> TodayStyle(a, b, c) } } }

    private fun bitmap(width: Float, height: Float, draw: (Canvas) -> Unit): Bitmap =
        Bitmap.createBitmap((width * density).toInt(), (height * density).toInt(), Bitmap.Config.ARGB_8888).also { draw(Canvas(it)) }

    private fun strip(p: Palette, style: TodayStyle, open: Int?, hours: Boolean, days: Int = 7): Bitmap {
        val width = 400f
        val renderer = TimelineRenderer(density, 1f, p, Locale.US, true)
        val span = TimeSpan(today - days / 2.0 + 0.5, days.toDouble())
        val room = width - if (hours) renderer.gutterDp else 0f
        val columns = ColumnLayout.columns(span, room.toDouble(), open?.let { it + 0.5 }, if (open == null) 0.0 else 1.0, SlideStyle.forWidth(room.toDouble()))
        val state = FrameState(
            data, marks, columns, span, open, (open ?: today) + 0.5, if (open == null) 0.0 else 1.0, 0f, today, 0, hours, HourRange(0, 24),
            WorkingTime.STANDARD, shadeDaysOff = true, shadeOffHours = false, todayStyle = style, bottomInset = 0f,
        )
        return bitmap(width, 500f) { it.drawColor(p.canvas); renderer.draw(it, state, width * density, 500 * density, 0f, 0f) }
    }

    private fun month(p: Palette, style: TodayStyle, open: Int?, tiles: Boolean): Bitmap {
        val width = if (tiles) 800f else 400f
        val renderer = MonthRenderer(density, 1f, p, Locale.US, true)
        val grid = MonthGrid.of(today, indexer, DayOfWeek.MONDAY)
        val at = grid.position(open ?: today)!!
        val focus = TileFocus(at.col + 0.5, at.row + 0.5)
        val top = renderer.headerDp.toDouble()
        val progress = if (open == null) 0.0 else 1.0
        val layout = if (tiles) GridLayout.tiles(grid, width.toDouble(), 700 - top, top, focus, progress, 1.0) else GridLayout.weeks(grid, width.toDouble(), 700 - top, top, focus, progress, 1.0)
        val state = GridState(data, marks, layout, tiles, open, focus, progress, 0.0, 0f, today, WorkingTime.STANDARD, true, style)
        return bitmap(width, 700f) { it.drawColor(p.canvas); renderer.draw(it, state, width * density, 700 * density) }
    }

    private fun painter(p: Palette, style: TodayStyle) =
        WidgetPainter(density, 1f, p, Locale.US, true, WidgetContent(data, marks, today, 0, WorkingTime.STANDARD, true, style))

    private fun widget(p: Palette, style: TodayStyle, open: Int) = painter(p, style).strip(WidgetDays(today - 2, open), 360f, 300f, full = true)

    /** What is on the picture: how much of today's background, and the longest upright line of the pure accent, in dp. */
    private class Seen(b: Bitmap, p: Palette, density: Float) {
        val pixels = IntArray(b.width * b.height).also { b.getPixels(it, 0, b.width, 0, 0, b.width, b.height) }
        val background = pixels.count { it == p.todayWash || it == p.todayCard }
        val upright = (0 until b.width).maxOf { x -> run(b.height) { y -> pixels[y * b.width + x] == p.accent } } / density

        private fun run(count: Int, isAccent: (Int) -> Boolean): Int {
            var best = 0
            var now = 0
            for (i in 0 until count) {
                now = if (isAccent(i)) now + 1 else 0
                if (now > best) best = now
            }
            return best
        }
    }

    /** [framed]: the open day's frame on the phone's month wears the accent whatever today does. */
    private fun check(name: String, framed: Boolean = false, draw: (Palette, TodayStyle) -> Bitmap) {
        for (p in palettes) for (style in styles) {
            val seen = Seen(draw(p, style), p, density)
            val which = "$name, ${if (p.dark) "dark" else "light"}, $style"
            assertEquals("$which: background ${seen.background}", style.background, seen.background > 400)
            if (framed) continue
            // A border runs down the day, a badge is 18 dp high at least, the tallest digit 14 dp.
            assertEquals("$which: border, ${seen.upright} dp", style.border, seen.upright > 30)
            if (!style.border) {
                assertEquals("$which: badge, ${seen.upright} dp", style.badge, seen.upright > 16)
                if (!style.badge) assertTrue("$which: the date in the accent", seen.pixels.any { it == p.todayText(null) })
            }
        }
    }

    @Test fun days() {
        check("days") { p, s -> strip(p, s, null, hours = false) }
        check("days, today open") { p, s -> strip(p, s, today, hours = false) }
        check("days, another day open") { p, s -> strip(p, s, today + 2, hours = false) }
        check("a year, today open") { p, s -> strip(p, s, today, hours = false, days = 365) }
    }

    @Test fun hours() {
        check("hours") { p, s -> strip(p, s, null, hours = true) }
        check("hours, today open") { p, s -> strip(p, s, today, hours = true) }
    }

    @Test fun month() {
        check("month") { p, s -> month(p, s, null, tiles = false) }
        check("month, today open", framed = true) { p, s -> month(p, s, today, tiles = false) }
    }

    @Test fun tiles() {
        check("tiles") { p, s -> month(p, s, null, tiles = true) }
        check("tiles, today open") { p, s -> month(p, s, today, tiles = true) }
        check("tiles, another day open") { p, s -> month(p, s, today + 1, tiles = true) }
    }

    @Test fun widget() {
        check("widget, today open") { p, s -> widget(p, s, today) }
        check("widget, another day open") { p, s -> widget(p, s, today + 1) }
        // Today alone has no column: only its date changes.
        for (p in palettes) for (s in styles) {
            val seen = Seen(painter(p, s).day(150f, 150f), p, density)
            assertEquals("today alone, $s: ${seen.upright} dp", s.badge, seen.upright > 16)
        }
    }

    @Test fun theSwitchesAreKept() {
        val app = InstrumentationRegistry.getInstrumentation().targetContext.applicationContext as CalSlideApplication
        val before = app.prefs.todayStyle
        try {
            app.prefs.todayBorder = false; app.prefs.todayBackground = true; app.prefs.todayBadge = false
            assertEquals(TodayStyle(border = false, background = true, badge = false), Prefs(app).todayStyle)
        } finally {
            app.prefs.todayBorder = before.border; app.prefs.todayBackground = before.background; app.prefs.todayBadge = before.badge
        }
    }
}
