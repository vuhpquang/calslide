package com.vuhpquang.calslide.widget

import android.graphics.Bitmap
import android.graphics.Canvas
import android.graphics.RectF
import com.vuhpquang.calslide.core.AllDayBar
import com.vuhpquang.calslide.core.CalEvent
import com.vuhpquang.calslide.core.EventLayout
import com.vuhpquang.calslide.core.Highlight
import com.vuhpquang.calslide.core.HighlightIndex
import com.vuhpquang.calslide.core.TodayStyle
import com.vuhpquang.calslide.core.WidgetDays
import com.vuhpquang.calslide.core.WidgetList
import com.vuhpquang.calslide.core.WorkingTime
import com.vuhpquang.calslide.data.CalendarData
import com.vuhpquang.calslide.timeline.DayPainter
import com.vuhpquang.calslide.timeline.Metrics
import com.vuhpquang.calslide.ui.theme.Palette
import java.time.Instant
import java.util.Locale
import kotlin.math.floor
import kotlin.math.max
import kotlin.math.min
import kotlin.math.roundToInt

/** What every widget shows at the moment it is drawn. */
class WidgetContent(
    val data: CalendarData, val highlights: HighlightIndex, val today: Int, val now: Long, val working: WorkingTime, val shadeDaysOff: Boolean,
    val todayStyle: TodayStyle,
) {
    fun isOver(e: CalEvent) = e.end <= now && e.start < now
}

/** Draws the widget's days with the app's own pieces, into a picture: a home screen can't run the canvas. */
class WidgetPainter(
    density: Float, fontScale: Float, palette: Palette, locale: Locale, private val is24Hour: Boolean, private val content: WidgetContent,
) : DayPainter(density, fontScale, palette, locale, is24Hour) {
    private val data = content.data
    private val today = content.today
    private val style = content.todayStyle
    private val name = paint(14f, palette.text, bold = true)
    private val badge = paint(17f, palette.text, bold = true, tabular = true)

    private fun picture(width: Float, height: Float, draw: (Canvas, Float, Float) -> Unit): Bitmap {
        val w = (width * density).roundToInt().coerceAtLeast(1)
        val h = (height * density).roundToInt().coerceAtLeast(1)
        return Bitmap.createBitmap(w, h, Bitmap.Config.ARGB_8888).also { draw(Canvas(it), w.toFloat(), h.toFloat()) }
    }

    // MARK: the days

    /** A bar over one or more days: a highlight's label or an all-day event. */
    private class Bar(val first: Int, val last: Int, val row: Int, val highlight: Highlight? = null, val event: CalEvent? = null)

    /** Five days, one open. [full] has the height for places and end times, and keeps what is over. */
    fun strip(days: WidgetDays, width: Float, height: Float, full: Boolean): Bitmap = picture(width, height) { canvas, w, h ->
        val d = density
        val ts = textScale
        val open = days.open
        val widths = days.widths(width)
        val lefts = widths.runningFold(0f) { x, it -> x + it * d }
        fun left(day: Int) = lefts[day - days.first]
        fun right(day: Int) = lefts[day - days.first + 1]

        stroke.color = palette.line
        stroke.strokeWidth = 1f
        for (day in days.range) {
            val off = content.shadeDaysOff && !content.working.isWorkDay(info(data, day).dow)
            fill.color = ground(content.highlights.tint(day), day == today && day != open && style.background, off)
            canvas.drawRect(left(day), 0f, right(day), h, fill)
            if (day != days.first && day != open && day - 1 != open) canvas.drawLine(left(day), 0f, left(day), h, stroke)
        }
        val inset = Metrics.CARD_INSET * d
        val card = RectF(left(open) + inset, inset, right(open) - inset, h - inset)
        fill.color = ground(content.highlights.tint(open), open == today && style.background, isOff = false, card = true)
        canvas.drawRoundRect(card, 12 * d, 12 * d, fill)
        if (style.border && today in days.range) todayBorder(canvas, left(today) + inset, inset, right(today) - inset, h - inset, 12 * d)
        if (open != today || !style.border) {
            stroke.color = palette.tertiary
            stroke.alpha = 127
            stroke.strokeWidth = d
            canvas.drawRoundRect(card, 12 * d, 12 * d, stroke)
            stroke.alpha = 255
        }

        for (day in days.range) if (day == open) openHeader(canvas, day, left(day), right(day)) else closedHeader(canvas, day, left(day), right(day))

        // A bar that reaches the open day is written out there; the others stay a line of their colour.
        val marks = content.highlights.rows(days.range)
        val bars = marks.bars.map { Bar(it.firstDay, it.lastDay, it.row, highlight = it.highlight) } +
            EventLayout.allDayRows(data.allDay(days.range), days.range, data.indexer).map { b: AllDayBar -> Bar(b.firstDay, b.lastDay, marks.count + b.row, event = b.event) }
        val rows = if (full) 3 else 2
        val below = HashMap<Int, Float>()
        var y = 40 * ts * d
        for (row in 0 until rows) {
            val inRow = bars.filter { it.row == row }
            for (b in inRow) {
                val written = open in b.first..b.last
                val side = (if (written) 2 else 3) * d
                val bottom = y + (if (written) 18 * ts else 5f) * d
                bar(canvas, b, left(b.first) + side, y, right(b.last) - side, bottom, if (written) left(open) else null, right(open))
                for (day in b.first..b.last) below[day] = bottom + 3 * d
            }
            y += (if (inRow.any { open in it.first..it.last }) 18 * ts + 3 else if (inRow.isEmpty()) 0f else 8f) * d
        }

        for (day in days.range) {
            val top = below[day] ?: (40 * ts * d)
            val events = data.day(day)?.timed.orEmpty()
            if (day == open) list(canvas, day, events, left(day), right(day), top, h, full, hiddenBars = bars.count { it.row >= rows && day in it.first..it.last })
            else for ((i, e) in events.take(max(0f, (h - top) / (7 * d)).toInt()).withIndex()) {
                fill.color = e.color
                canvas.drawRoundRect(left(day) + 5 * d, top + i * 7 * d, right(day) - 5 * d, top + (i * 7 + 5) * d, 2 * d, 2 * d, fill)
            }
        }
    }

    private fun openHeader(canvas: Canvas, day: Int, left: Float, right: Float) {
        val d = density * textScale
        val number = info(data, day).number
        val box = RectF(left + 8 * density, 8 * density, left + 8 * density + 30 * d, 8 * density + 24 * d)
        if (day == today && style.badge) {
            fill.color = palette.accent
            canvas.drawRoundRect(box, 8 * density, 8 * density, fill)
        }
        badge.color = if (day == today) todayNumber(style, content.highlights.tint(day)) else palette.text
        canvas.label(number, box.centerX() - badge.measureText(number) / 2, center(badge, box.centerY()), badge)
        val room = right - box.right - 14 * density
        val i = info(data, day)
        canvas.label(if (name.measureText(i.full) <= room) i.full else i.short, box.right + 6 * density, center(name, box.centerY()), name)
    }

    private fun closedHeader(canvas: Canvas, day: Int, left: Float, right: Float) {
        val d = density * textScale
        val i = info(data, day)
        val x = (left + right) / 2
        val letter = if (sparse.measureText(i.short) + 8 * density <= right - left && right - left > 48 * d) i.short else i.narrow
        canvas.label(letter, x - sparse.measureText(letter) / 2, center(sparse, 12 * d), sparse)
        val nw = bar.measureText(i.number)
        if (day == today && style.badge) {
            fill.color = palette.accent
            canvas.drawRoundRect(x - nw / 2 - 5 * density, 18 * d, x + nw / 2 + 5 * density, 36 * d, 6 * density, 6 * density, fill)
        }
        bar.color = if (day == today) todayNumber(style, content.highlights.tint(day)) else palette.text
        canvas.label(i.number, x - nw / 2, center(bar, 27 * d), bar)
        bar.color = palette.text
    }

    /** [label] is where the open day starts, null for a bar that isn't written out. */
    private fun bar(canvas: Canvas, b: Bar, x: Float, y: Float, right: Float, bottom: Float, label: Float?, labelEnd: Float) {
        val d = density
        val color = b.highlight?.let { palette.highlight(it.color) } ?: b.event!!.color
        if (label == null) {
            fill.color = color
            canvas.drawRoundRect(x, y, right, bottom, 2 * d, 2 * d, fill)
            return
        }
        if (b.highlight != null) pill(canvas, b.highlight.copy(label = ""), x, y, right, bottom, right) else {
            fill.color = eventFill(color)
            canvas.drawRoundRect(x, y, right, bottom, 5 * d, 5 * d, fill)
        }
        val from = max(x, label) + 9 * d
        val text = cut(b.highlight?.label ?: b.event!!.title, min(right, labelEnd) - from - 6 * d, bar)
        if (text.isNotEmpty()) canvas.label(text, from, center(bar, (y + bottom) / 2), bar)
    }

    private fun list(canvas: Canvas, day: Int, all: List<CalEvent>, left: Float, right: Float, top: Float, height: Float, full: Boolean, hiddenBars: Int) {
        val d = density
        val events = if (full || day != today) all else all.filterNot(content::isOver)
        val h = (if (full) 44f else 25f) * textScale * d
        val step = h + 3 * d
        val finished = if (day == today) events.takeWhile(content::isOver).size else 0
        val shown = WidgetList.shown(
            events.size, finished, room = floor((height - top - 3 * d) / step).toInt(), less = floor((height - top - 20 * textScale * d) / step).toInt(), others = hiddenBars > 0,
        )
        for ((i, e) in events.slice(shown).withIndex()) row(canvas, data, e, left + 6 * d, top + i * step, right - 6 * d, top + i * step + h)
        val hidden = events.size - events.slice(shown).size + hiddenBars
        val end = top + events.slice(shown).size * step
        if (hidden > 0) canvas.label("+$hidden more", left + 16 * d, center(small, end + 7 * d * textScale), small)
        else if (events.isEmpty()) canvas.label(nothing(day), left + 16 * d, center(small, end + 12 * d * textScale), small)
    }

    private fun nothing(day: Int) = if (data.day(day)?.let { it.timed.isEmpty() && it.allDay.isEmpty() } != false) "No events" else "Nothing else"

    // MARK: today alone

    /** Today and what is still to come. */
    fun day(width: Float, height: Float): Bitmap = picture(width, height) { canvas, w, h ->
        val d = density
        val ts = textScale
        val i = info(data, today)
        val middle = 14 * ts * d
        canvas.label(i.short, 4 * d, center(name, middle), name)
        val nw = badge.measureText(i.number)
        val x = 4 * d + name.measureText(i.short) + 8 * d
        if (style.badge) {
            fill.color = palette.accent
            canvas.drawRoundRect(x, middle - 11 * ts * d, x + nw + 12 * d, middle + 11 * ts * d, 8 * d, 8 * d, fill)
        }
        badge.color = todayNumber(style, tint = null)
        canvas.label(i.number, if (style.badge) x + 6 * d else x, center(badge, middle), badge)

        val top = 32 * ts * d
        val row = 36 * ts * d
        val fits = max(0, floor((h - top + 3 * d) / (row + 3 * d)).toInt())
        // The hours come first; what lasts all day takes the lines they leave.
        val events = (data.day(today)?.timed.orEmpty().filterNot(content::isOver) + data.day(today)?.allDay.orEmpty()).take(fits)
        if (events.isEmpty()) canvas.label(nothing(today), 4 * d, center(small, top + 12 * ts * d), small)
        val times = small.measureText(if (is24Hour) "00:00" else "12:00")
        for ((n, e) in events.withIndex()) {
            val y = top + n * (row + 3 * d)
            val radius = Metrics.EVENT_RADIUS * d
            fill.color = eventFill(e.color)
            canvas.drawRoundRect(0f, y, w, y + row, radius, radius, fill)
            stripe(canvas, e.color, 0f, y, y + row)
            var from = 11 * d
            if (!e.isAllDay) {
                canvas.label(nowFormat.format(Instant.ofEpochMilli(e.start).atZone(data.indexer.zone)), from, center(small, y + row / 2), small)
                from += times + 8 * d
            }
            canvas.label(cut(e.title, w - from - 6 * d, title), from, center(title, y + row / 2), title)
        }
    }
}
