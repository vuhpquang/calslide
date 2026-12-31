package com.vuhpquang.calslide.timeline

import android.graphics.Canvas
import android.graphics.Path
import com.vuhpquang.calslide.core.AllDayBar
import com.vuhpquang.calslide.core.CalEvent
import com.vuhpquang.calslide.core.EventLayout
import com.vuhpquang.calslide.core.GridLayout
import com.vuhpquang.calslide.core.HighlightIndex
import com.vuhpquang.calslide.core.HighlightRows
import com.vuhpquang.calslide.core.TileFocus
import com.vuhpquang.calslide.core.TodayStyle
import com.vuhpquang.calslide.core.WeekRow
import com.vuhpquang.calslide.core.WorkingTime
import com.vuhpquang.calslide.data.CalendarData
import com.vuhpquang.calslide.ui.theme.Palette
import java.util.Locale
import kotlin.math.abs
import kotlin.math.ceil
import kotlin.math.max
import kotlin.math.min

/** Everything one frame of the month grid depends on. */
class GridState(
    val data: CalendarData,
    val highlights: HighlightIndex,
    val layout: GridLayout,
    /** Tiles that open in place; otherwise the open day hangs in a frame under its week. */
    val tiles: Boolean,
    val openDay: Int?,
    val focus: TileFocus,
    val openness: Double,
    val turning: Double,
    val scroll: Float,
    val today: Int,
    val working: WorkingTime,
    val shadeDaysOff: Boolean,
    val todayStyle: TodayStyle,
)

/** Draws the month: the phone's even weeks with the open day's frame, and the tablet's tiles. */
class MonthRenderer(density: Float, fontScale: Float, palette: Palette, locale: Locale, is24Hour: Boolean) :
    DayPainter(density, fontScale, palette, locale, is24Hour) {
    /** The weekday names. */
    val headerDp = HEADER * textScale

    private val dateTile = paint(15f, palette.text, bold = true, tabular = true)
    private val monthName = paint(12f, palette.secondary, bold = true)
    private val shape = Path()
    private val tab = Path()

    var maxScroll = 0f
        private set

    /** All-day events per week, valid for one data revision. */
    private val weekBars = HashMap<Int, List<AllDayBar>>()

    private fun bars(data: CalendarData, week: IntRange) = weekBars.getOrPut(week.first) {
        EventLayout.allDayRows(data.allDay(week), week, data.indexer)
    }

    // MARK: the frame

    fun draw(canvas: Canvas, s: GridState, widthPx: Float, heightPx: Float) {
        if (refresh(s.data)) weekBars.clear()
        val d = density
        val regions = ArrayList<HitRegion>()
        val labels = ArrayList<PillRegion>()
        maxScroll = 0f
        summaryButton = null

        for ((c, column) in s.layout.columns.withIndex()) {
            val i = info(s.data, s.layout.grid.weeks[0][c])
            val x = (column.x * d).toFloat()
            val name = if (column.width >= 40 * textScale) i.short else i.narrow
            val left = if (column.width >= WIDE_TILE) x + 10 * d else x + ((column.width * d).toFloat() - weekday.measureText(name)) / 2
            canvas.label(name, left, center(weekday, headerDp * d / 2), weekday)
        }

        canvas.save()
        canvas.clipRect(0f, headerDp * d, widthPx, heightPx)
        canvas.translate(0f, (s.turning * TURN * d).toFloat())
        for ((r, week) in s.layout.rows.withIndex()) ground(canvas, s, r, week)
        lines(canvas, s, widthPx)
        if (s.tiles) for ((r, week) in s.layout.rows.withIndex()) cards(canvas, s, r, week)
        else for ((r, week) in s.layout.rows.withIndex()) if (week.frame > 1) frame(canvas, s, r, week, widthPx)
        if (s.todayStyle.border) todayOutline(canvas, s)
        for ((r, week) in s.layout.rows.withIndex()) week(canvas, s, r, week, regions, labels)
        if (!s.tiles) agenda(canvas, s, widthPx, regions, labels)
        canvas.restore()
        if (s.turning != 0.0) {
            fill.color = palette.canvas
            fill.alpha = (abs(s.turning) * 255).toInt().coerceIn(0, 255)
            canvas.drawRect(0f, headerDp * d, widthPx, heightPx, fill)
            fill.alpha = 255
        }
        hits = regions
        pills = labels
    }

    private fun isOff(s: GridState, day: Int) = s.shadeDaysOff && !s.working.isWorkDay(info(s.data, day).dow)

    private fun ground(s: GridState, day: Int, card: Boolean = false) = ground(s.highlights.tint(day), day == s.today && s.todayStyle.background, isOff(s, day), card)

    private fun ground(canvas: Canvas, s: GridState, r: Int, week: WeekRow) {
        val y = (week.y * density).toFloat()
        val bottom = (week.bottom * density).toFloat()
        for ((c, column) in s.layout.columns.withIndex()) {
            val color = ground(s, s.layout.grid.weeks[r][c])
            if (color == palette.canvas) continue
            fill.color = color
            canvas.drawRect((column.x * density).toFloat(), y, (column.right * density).toFloat(), bottom, fill)
        }
    }

    private fun lines(canvas: Canvas, s: GridState, width: Float) {
        stroke.color = palette.line
        stroke.strokeWidth = 1f
        for (week in s.layout.rows) {
            val y = (week.y * density).toFloat()
            canvas.drawLine(0f, y, width, y, stroke)
            for (column in s.layout.columns.drop(1)) {
                val x = (column.x * density).toFloat()
                canvas.drawLine(x, y, x, (week.bottom * density).toFloat(), stroke)
            }
        }
        val end = (s.layout.rows.last().end * density).toFloat()
        canvas.drawLine(0f, end, width, end, stroke)
    }

    // MARK: what is open

    private fun rowShare(s: GridState, r: Int): Float = (s.openness * (1 - abs(r + 0.5 - s.focus.y)).coerceIn(0.0, 1.0)).toFloat()

    /** 0…1: how much of the open tile this one is; the four around a finger share it. */
    private fun cardShare(s: GridState, r: Int, c: Int): Float =
        if (s.tiles) rowShare(s, r) * (1 - abs(c + 0.5 - s.focus.x)).coerceIn(0.0, 1.0).toFloat() else 0f

    private fun cards(canvas: Canvas, s: GridState, r: Int, week: WeekRow) {
        if (rowShare(s, r) <= 0.02f) return
        val inset = Metrics.CARD_INSET * density
        val radius = Metrics.CARD_RADIUS * density
        for ((c, column) in s.layout.columns.withIndex()) {
            val share = cardShare(s, r, c)
            if (share <= 0.02f) continue
            val day = s.layout.grid.weeks[r][c]
            val x = (column.x * density).toFloat() + inset
            val right = (column.right * density).toFloat() - inset
            val y = (week.y * density).toFloat() + inset
            val bottom = (week.bottom * density).toFloat() - inset
            fill.color = ground(s, day, card = true)
            fill.alpha = (share * 255).toInt()
            canvas.drawRoundRect(x, y, right, bottom, radius, radius, fill)
            fill.alpha = 255
            if (day == s.today && s.todayStyle.border) continue // its own outline takes the card's place
            stroke.color = palette.tertiary
            stroke.alpha = (share * 127).toInt()
            stroke.strokeWidth = density
            canvas.drawRoundRect(x, y, right, bottom, radius, radius, stroke)
            stroke.alpha = 255
        }
    }

    /** The open day's frame under its week, with the day's own cell as its tab. A week it slides away from keeps an empty one. */
    private fun frame(canvas: Canvas, s: GridState, r: Int, week: WeekRow, width: Float) {
        val d = density
        val inset = Metrics.CARD_INSET * d
        val top = (week.bottom * d).toFloat()
        val bottom = (week.end * d).toFloat() - FRAME_GAP * d
        fill.color = palette.canvas
        canvas.drawRect(0f, top, width, (week.end * d).toFloat(), fill)
        if (bottom - top < 2 * d) return
        val radius = min(Metrics.CARD_RADIUS * d, (bottom - top) / 2)
        shape.rewind()
        shape.addRoundRect(inset, top, width - inset, bottom, radius, radius, Path.Direction.CW)
        val open = s.openDay
        val at = open?.let(s.layout.grid::position)
        if (at != null && at.row == r) {
            // The tab glides along its week with the finger.
            val shift = (s.focus.x - (at.col + 0.5)).takeIf { abs(it) <= 1.0 } ?: 0.0
            val column = s.layout.columns[at.col]
            val x = ((column.x + shift * column.width) * d).toFloat().coerceIn(0f, width - (column.width * d).toFloat())
            val corner = TAB_RADIUS * d
            tab.rewind()
            tab.addRoundRect(
                x + inset, (week.y * d).toFloat() + inset, x + (column.width * d).toFloat() - inset, top + radius + corner,
                floatArrayOf(corner, corner, corner, corner, 0f, 0f, 0f, 0f), Path.Direction.CW,
            )
            shape.op(tab, Path.Op.UNION)
        }
        fill.color = if (open == null) palette.card else ground(s, open, card = true)
        canvas.drawPath(shape, fill)
        stroke.color = palette.accent
        // The frame a slide only leans towards is a hint of one.
        stroke.alpha = (min(1.0, 2 * week.frame / s.layout.rows.sumOf { it.frame }) * 255).toInt()
        stroke.strokeWidth = 1.5f * d
        canvas.drawPath(shape, stroke)
        stroke.alpha = 255
    }

    /** Round today, except where the open day's frame already goes round it. */
    private fun todayOutline(canvas: Canvas, s: GridState) {
        val at = s.layout.grid.position(s.today) ?: return
        if (!s.tiles && s.openDay == s.today) return
        val column = s.layout.columns[at.col]
        val week = s.layout.rows[at.row]
        val inset = Metrics.CARD_INSET * density
        val radius = min(Metrics.CARD_RADIUS, column.width.toFloat() / 3) * density
        todayBorder(
            canvas, (column.x * density).toFloat() + inset, (week.y * density).toFloat() + inset,
            (column.right * density).toFloat() - inset, (week.bottom * density).toFloat() - inset, radius,
        )
    }

    // MARK: a week

    private fun week(canvas: Canvas, s: GridState, r: Int, week: WeekRow, regions: MutableList<HitRegion>, labels: MutableList<PillRegion>) {
        val d = density
        val days = s.layout.grid.weeks[r]
        val columns = s.layout.columns
        val open = if (s.tiles) rowShare(s, r) else 0f
        // Tiles tall enough write their first all-day event out; the others keep a line of its colour until their week opens.
        val roomy = s.tiles && s.layout.rows.minOf { it.height } >= ROOMY * textScale
        val barHeight = lerp(if (roomy) 17f * textScale else 4f, Metrics.ALL_DAY_BAR * textScale, open) * d
        val step = lerp(if (roomy) 19f * textScale else 6f, Metrics.ALL_DAY_ROW * textScale, open) * d
        val most = if (roomy) lerp(1f, MAX_BARS, ((open - 0.25f) * 2).coerceIn(0f, 1f)) else MAX_BARS
        val y = (week.y * d).toFloat()
        val bottom = (week.bottom * d).toFloat()
        val barsTop = y + DATE * textScale * d
        val marks = s.highlights.rows(days.first()..days.last())
        val bars = bars(s.data, days.first()..days.last())
        val rows = min(marks.count + (bars.maxOfOrNull { it.row + 1 } ?: 0).toFloat(), most)
        val eventsTop = barsTop + rows * step + if (rows > 0) 3 * d else 0f

        canvas.save()
        canvas.clipRect(0f, y, canvas.width.toFloat(), bottom)
        canvas.save()
        canvas.clipRect(0f, y, canvas.width.toFloat(), barsTop + rows * step)
        val shownRows = ceil(rows).toInt()
        for (b in marks.bars) {
            val x = (columns[b.firstDay - days.first()].x * d).toFloat() + 3 * d
            val right = (columns[b.lastDay - days.first()].right * d).toFloat() - 3 * d
            val at = barsTop + b.row * step
            if (b.row >= shownRows) continue
            if (barHeight < 12 * d) {
                fill.color = palette.highlight(b.highlight.color)
                canvas.drawRoundRect(x, at, right, at + barHeight, barHeight / 2, barHeight / 2, fill)
            } else if (pill(canvas, b.highlight, x, at, right, at + barHeight, right)) {
                labels.add(PillRegion(b.highlight, x / d, at / d, right / d, (at + step) / d))
            }
        }
        for (b in bars) {
            val row = marks.count + b.row
            if (row >= shownRows) continue
            val x = (columns[b.firstDay - days.first()].x * d).toFloat() + 3 * d
            val right = (columns[b.lastDay - days.first()].right * d).toFloat() - 3 * d
            val at = barsTop + row * step
            val radius = min(5 * d, barHeight / 2)
            fill.color = if (barHeight < 12 * d) b.event.color else eventFill(b.event.color)
            canvas.drawRoundRect(x, at, right, at + barHeight, radius, radius, fill)
            if (barHeight < 14 * d) continue
            val title = cut(b.event.title, right - x - 12 * d, bar)
            if (title.isNotEmpty()) canvas.label(title, x + 7 * d, center(bar, at + barHeight / 2), bar)
            regions.add(HitRegion(b.event, x / d, at / d, right / d, (at + step) / d))
        }
        canvas.restore()

        for ((c, day) in days.withIndex()) {
            val share = cardShare(s, r, c)
            val x = (columns[c].x * d).toFloat()
            val w = (columns[c].width * d).toFloat()
            val hiddenBars = bars.count { marks.count + it.row >= shownRows && day in it.firstDay..it.lastDay }
            val hidden = hiddenBars + events(canvas, s, day, x, w, eventsTop, bottom - (if (day == s.today) 5 else 3) * d, share, hiddenBars, regions)
            if (day !in s.layout.grid.monthDays && !(day == s.openDay && s.openness > 0.5)) {
                // Days of the months around, faded into their own ground.
                fill.color = ground(s, day)
                fill.alpha = ((1 - share) * OUTSIDE).toInt()
                // From line to line, so nothing of a bar that goes on shows through between two of them.
                canvas.drawRect(if (c > 0 && days[c - 1] !in s.layout.grid.monthDays) x else x + 1, barsTop - 2 * d, x + w, bottom, fill)
                fill.alpha = 255
            }
            date(canvas, s, day, x, w, y, share, if (s.tiles && share <= 0.5f) hidden else 0)
        }
        canvas.restore()
    }

    private fun date(canvas: Canvas, s: GridState, day: Int, x: Float, w: Float, y: Float, share: Float, hidden: Int) {
        val d = density
        val i = info(s.data, day)
        val wide = w >= WIDE_TILE * d
        val number = if (wide) dateTile else if (dateSmall.measureText("00") + 3 * d <= w) dateSmall else dateTight
        val nw = number.measureText(i.number)
        val left = if (wide) x + 10 * d else x + (w - nw) / 2
        val middle = y + 15 * d * textScale
        if (day == s.today && s.todayStyle.badge) {
            fill.color = palette.accent
            val half = if (wide) nw / 2 + 5 * d else min(w / 2 - 0.5f * d, max(nw / 2 + 4 * d, 11 * d))
            canvas.drawRoundRect(left + nw / 2 - half, middle - 11 * d * textScale, left + nw / 2 + half, middle + 11 * d * textScale, 7 * d, 7 * d, fill)
        }
        number.color = if (day == s.today) todayNumber(s.todayStyle, s.highlights.tint(day)) else if (day in s.layout.grid.monthDays) palette.text else palette.tertiary
        canvas.label(i.number, left, center(number, middle), number)
        if (wide && i.isFirst) canvas.label(i.month, left + nw + 8 * d, center(monthName, middle), monthName)
        if (hidden > 0 && w > 70 * d * textScale) {
            val text = "+$hidden"
            canvas.label(text, x + w - 8 * d - small.measureText(text), center(small, middle), small)
        }
        if (share > 0) summaryIcon(canvas, x + w - 24 * d, middle + 2 * d, share)
    }

    /** A cell's events, as many as fit. Returns how many don't; the open tile says so itself. */
    private fun events(
        canvas: Canvas, s: GridState, day: Int, x: Float, w: Float, top: Float, bottom: Float, share: Float, hiddenBars: Int, regions: MutableList<HitRegion>,
    ): Int {
        val d = density
        val events = s.data.day(day)?.timed.orEmpty()
        val isOpen = share > 0.5f
        if (events.isEmpty()) {
            if (isOpen && s.data.isLoaded(day)) {
                small.alpha = ((share - 0.5f) * 2 * 255).toInt()
                canvas.label(if (s.data.day(day)?.allDay.isNullOrEmpty()) "No events" else "Nothing else", x + 14 * d, center(small, top + 12 * d * textScale), small)
                small.alpha = 255
            }
            return 0
        }
        val ticks = !s.tiles || w < 64 * d * textScale
        val h = (if (ticks) Metrics.TICK else lerp(18f, 26f, share) * textScale) * d
        val gap = (if (ticks) 2 else 3) * d
        val step = h + gap
        val inset = if (!ticks) lerp(3f, 7f, share) * d else max(3 * d, w * 0.12f)
        var fits = max(0f, (bottom - top + gap) / step).toInt()
        val more = isOpen && (events.size > fits || hiddenBars > 0)
        if (more) fits = max(0f, (bottom - top - 18 * d * textScale) / step).toInt()
        val shown = min(fits, events.size)
        for (i in 0 until shown) {
            val y = top + i * step
            row(canvas, s.data, events[i], x + inset, y, x + w - inset, y + h)
            if (isOpen) regions.add(HitRegion(events[i], x / d, y / d, (x + w) / d, (y + step) / d))
        }
        val hidden = events.size - shown
        if (more && hidden + hiddenBars > 0) canvas.label("+${hidden + hiddenBars} more", x + inset + 10 * d, center(small, top + shown * step + 8 * d * textScale), small)
        return hidden
    }

    // MARK: the phone's open day

    private fun agenda(canvas: Canvas, s: GridState, width: Float, regions: MutableList<HitRegion>, labels: MutableList<PillRegion>) {
        val d = density
        val day = s.openDay ?: return
        val at = s.layout.grid.position(day) ?: return
        val week = s.layout.rows[at.row]
        if (week.frame < 40) return
        val top = (week.bottom * d).toFloat()
        val bottom = (week.end * d).toFloat() - (FRAME_GAP + Metrics.CARD_INSET) * d
        val full = s.layout.rows.sumOf { it.frame }.toFloat()
        val share = (s.openness * week.frame / full).toFloat()
        canvas.save()
        canvas.clipRect(0f, top - d, width, bottom)

        // One line for what lasts all day, or the day's name; the summary button at its end.
        val head = HEAD * textScale * d
        val middle = top + 9 * d + head / 2 - 2 * d
        val button = width - 30 * d
        val events = s.data.day(day)
        val marks = s.highlights.on(day).filter { it.label.isNotEmpty() }
        val allDay = events?.allDay.orEmpty()
        val end = button - 20 * d
        val chip = Metrics.ALL_DAY_BAR * textScale * d / 2
        var x = 10 * d
        var left = marks.size + allDay.size
        // The names share the line; the last one takes what is left, and what doesn't fit is counted.
        fun room(text: String): Float? {
            val rest = if (left > 1) 34 * d * textScale else 0f
            val w = min(bar.measureText(text) + 20 * d, end - x - rest)
            return w.takeIf { it >= 50 * d }
        }
        for (h in marks) {
            val w = room(h.label) ?: break
            pill(canvas, h, x, middle - chip, x + w, middle + chip, width)
            labels.add(PillRegion(h, x / d, top / d, (x + w) / d, (top + head + 9 * d) / d))
            x += w + 5 * d
            left--
        }
        if (left <= allDay.size) for (e in allDay) {
            val w = room(e.title) ?: break
            fill.color = eventFill(e.color)
            canvas.drawRoundRect(x, middle - chip, x + w, middle + chip, 5 * d, 5 * d, fill)
            canvas.label(cut(e.title, w - 14 * d, bar), x + 8 * d, center(bar, middle), bar)
            regions.add(HitRegion(e, x / d, top / d, (x + w) / d, (top + head + 9 * d) / d))
            x += w + 5 * d
            left--
        }
        if (left > 0) canvas.label("+$left", x + 3 * d, center(small, middle), small)
        if (marks.isEmpty() && allDay.isEmpty()) canvas.label(info(s.data, day).full, 14 * d, center(weekday, middle), weekday)
        summaryIcon(canvas, button, middle, share)

        val listTop = top + 9 * d + head
        val timed: List<CalEvent> = events?.timed.orEmpty()
        val h = 44 * textScale * d
        val step = h + 3 * d
        if (timed.isEmpty() && s.data.isLoaded(day)) {
            small.alpha = ((share - 0.6f) / 0.4f * 255).toInt().coerceIn(0, 255)
            canvas.label(if (allDay.isEmpty()) "No events" else "Nothing else", 14 * d, center(small, listTop + 14 * d * textScale), small)
            small.alpha = 255
        }
        maxScroll = max(0f, (timed.size * step + 5 * d - (bottom - listTop)) / d)
        canvas.clipRect(0f, listTop - 2 * d, width, bottom)
        for ((i, e) in timed.withIndex()) {
            val y = listTop + i * step - s.scroll * d
            if (y > bottom || y + h < listTop) continue
            row(canvas, s.data, e, 8 * d, y, width - 8 * d, y + h)
            if (share > 0.5f) regions.add(HitRegion(e, 0f, max(y, listTop) / d, width / d, min(y + step, bottom) / d))
        }
        canvas.restore()
    }

    private companion object {
        const val HEADER = 24f
        /** Down to where a cell's bars start. */
        const val DATE = 28f
        /** A tile from this width has its date on the left and room beside it. */
        const val WIDE_TILE = 90f
        const val ROOMY = 100
        const val MAX_BARS = 4f
        const val TURN = 24
        const val FRAME_GAP = 4f
        const val TAB_RADIUS = 12f
        /** The frame's first line. */
        const val HEAD = 27f
        /** How much of a day outside the month its ground covers, of 255. */
        const val OUTSIDE = 140
    }
}
