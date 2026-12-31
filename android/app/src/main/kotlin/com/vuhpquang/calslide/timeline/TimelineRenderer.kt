package com.vuhpquang.calslide.timeline

import android.graphics.Canvas
import android.graphics.Paint
import android.graphics.Path
import com.vuhpquang.calslide.core.AllDayBar
import com.vuhpquang.calslide.core.CalEvent
import com.vuhpquang.calslide.core.Column
import com.vuhpquang.calslide.core.EventLayout
import com.vuhpquang.calslide.core.HighlightIndex
import com.vuhpquang.calslide.core.HourRange
import com.vuhpquang.calslide.core.SlideStyle
import com.vuhpquang.calslide.core.TimeSpan
import com.vuhpquang.calslide.core.TimedFrame
import com.vuhpquang.calslide.core.TodayStyle
import com.vuhpquang.calslide.core.WorkingTime
import com.vuhpquang.calslide.data.CalendarData
import com.vuhpquang.calslide.ui.theme.Palette
import java.time.DayOfWeek
import java.time.Instant
import java.time.LocalTime
import java.util.Locale
import kotlin.math.abs
import kotlin.math.max
import kotlin.math.min

/** Canvas sizes in dp (DESIGN.md, "Android"). */
object Metrics {
    const val HEADER = 56f
    const val GUTTER_MIN = 40f
    const val ALL_DAY_ROW = 24f
    const val ALL_DAY_BAR = 21f
    const val ALL_DAY_MAX = 3
    const val ROW = 24f
    const val AGENDA_ROW = 52f
    const val TICK = 5f
    const val STRIPE = 3f
    const val CARD_INSET = 1.5f
    const val CARD_RADIUS = 14f
    const val EVENT_RADIUS = 6f
    const val MIN_BLOCK = 17f
    const val DENSITY_BAR = 96f
    const val TODAY_BORDER = 1.75f
    /** From this width on a day has room for its border (the Mac's `compactMin`). */
    const val TODAY_MIN = 15f
}

/** Everything one frame depends on. */
class FrameState(
    val data: CalendarData,
    val highlights: HighlightIndex,
    val columns: List<Column>,
    val span: TimeSpan,
    val openDay: Int?,
    val focus: Double,
    val openness: Double,
    val scroll: Float,
    val today: Int,
    val nowMillis: Long,
    val timeSlots: Boolean,
    val hours: HourRange,
    val working: WorkingTime,
    val shadeDaysOff: Boolean,
    val shadeOffHours: Boolean,
    val todayStyle: TodayStyle,
    val bottomInset: Float,
)

/**
 * Draws the strip in one pass with the platform canvas: header, all-day bars and events from the same columns,
 * so they can't drift apart. Strings and truncations are cached; a slide only moves rectangles.
 */
class TimelineRenderer(density: Float, fontScale: Float, palette: Palette, locale: Locale, is24Hour: Boolean) :
    DayPainter(density, fontScale, palette, locale, is24Hour) {
    val headerDp = Metrics.HEADER * (1 + (textScale - 1) * 0.7f)
    val allDayRowDp = Metrics.ALL_DAY_ROW * textScale
    /** The hours' own column, wide enough for its widest label at any font size. */
    val gutterDp = run {
        val labels = listOf(10, 12, 22).map { hourFormat.format(LocalTime.of(it, 0)) } + nowFormat.format(LocalTime.of(10, 0))
        max(Metrics.GUTTER_MIN, labels.maxOf(hour::measureText) / density + 9)
    }

    var maxScroll = 0f
        private set

    // MARK: caches, valid for one data revision

    private val slots = HashMap<Long, List<TimedFrame>>()
    private var slotHours: HourRange? = null
    private var slotHeight = 0f
    private var openWidth = 230.0

    // MARK: the frame

    /** [pillRows] and [allDayRows] may be fractional while the band under the header grows or shrinks. */
    fun draw(canvas: Canvas, s: FrameState, widthPx: Float, heightPx: Float, pillRows: Float, allDayRows: Float) {
        if (refresh(s.data) || slotHours != s.hours) {
            slots.clear()
            slotHours = s.hours
        }
        val d = density
        val header = headerDp * d
        val allDayTop = header + 3 * d
        val pillsBottom = allDayTop + pillRows * allDayRowDp * d
        val top = if (pillRows + allDayRows > 0) pillsBottom + allDayRows * allDayRowDp * d else header
        val gutter = if (s.timeSlots) gutterDp * d else 0f
        val regions = ArrayList<HitRegion>()
        val labels = ArrayList<PillRegion>()
        maxScroll = 0f
        summaryButton = null

        canvas.save()
        canvas.translate(gutter, 0f)
        canvas.clipRect(0f, 0f, widthPx - gutter, heightPx)

        val stripWidth = (widthPx - gutter) / d
        openWidth = SlideStyle.forWidth(stripWidth.toDouble()).openWidth
        val uniform = stripWidth / s.span.dayCount
        val densityZoom = uniform < 6
        val hourTop = top + 8 * d
        val hourBottom = heightPx - s.bottomInset - 8 * d

        if (slotHeight != hourBottom - hourTop) {
            slotHeight = hourBottom - hourTop
            slots.clear()
        }

        for (c in s.columns) background(canvas, s, c, densityZoom, hourTop, hourBottom, heightPx)
        if (!densityZoom || s.openness > 0) for (c in s.columns) card(canvas, s, c, heightPx, hourTop, hourBottom)
        if (s.todayStyle.border) todayOutline(canvas, s, heightPx)
        if (s.timeSlots) hourLines(canvas, s, hourTop, hourBottom, widthPx - gutter)

        header(canvas, s, header, densityZoom)
        val bars = EventLayout.allDayRows(s.data.allDay(s.span.visibleDays), s.span.visibleDays, s.data.indexer)
        if (pillRows > 0) highlights(canvas, s, allDayTop, pillsBottom, stripWidth * d, labels)
        if (allDayRows > 0) allDay(canvas, s, bars, pillsBottom, top, regions)

        for (c in s.columns) {
            val w = (c.width * d).toFloat()
            val x = (c.x * d).toFloat()
            if (densityZoom && c.width < 6) {
                val busy = s.data.busyHours(c.day)
                if (busy > 0) {
                    fill.color = Palette.mix(palette.accent, palette.canvas, 0.35f + 0.4f * min(busy / 8f, 1f))
                    canvas.drawRect(x, top + 6 * d, x + max(w - 0.3f * d, 0.7f * d), top + 6 * d + max(2f, min(busy / 8f, 1.5f) * Metrics.DENSITY_BAR) * d, fill)
                }
            } else if (s.timeSlots) {
                slotColumn(canvas, s, c, x, w, hourTop, hourBottom, regions)
            } else {
                stackColumn(canvas, s, c, x, w, top + 4 * d, heightPx - s.bottomInset, bars, regions)
            }
        }
        canvas.restore()
        if (s.timeSlots) gutter(canvas, s, header, hourTop, hourBottom, gutter)
        hits = regions
        pills = labels
    }

    // MARK: columns

    private fun background(canvas: Canvas, s: FrameState, c: Column, densityZoom: Boolean, hourTop: Float, hourBottom: Float, height: Float) {
        val x = (c.x * density).toFloat()
        val right = (c.right * density).toFloat()
        val isOff = !s.working.isWorkDay(info(s.data, c.day).dow)
        val tint = s.highlights.tint(c.day)
        val shaded = c.day == s.today && s.todayStyle.background && !densityZoom
        if (tint != null || shaded) {
            fill.color = ground(tint, shaded, isOff = false)
            canvas.drawRect(x, 0f, right, height, fill)
        }
        if (!densityZoom) {
            val off = ground(tint, shaded, isOff = true)
            if (isOff && s.shadeDaysOff) {
                fill.color = off
                canvas.drawRect(x, 0f, right, height, fill)
            } else if (s.timeSlots && s.shadeOffHours && !isOff) {
                fill.color = off
                offHours(canvas, s, x, right, headerDp * density, height, hourTop, hourBottom)
            }
        }
        if (c.width >= 6 || info(s.data, c.day).isFirst) {
            stroke.strokeWidth = 1f
            stroke.color = if (info(s.data, c.day).isFirst) palette.tertiary else palette.line
            canvas.drawLine(x, 0f, x, height, stroke)
        }
    }

    /** The hours outside working time, in the current fill; the first and last reach [from] and [to]. */
    private fun offHours(canvas: Canvas, s: FrameState, x: Float, right: Float, from: Float, to: Float, hourTop: Float, hourBottom: Float) {
        val start = s.hours.start * 60
        val span = (s.hours.end - s.hours.start) * 60f
        for (r in s.working.offHourRanges(s.hours)) {
            val a = if (r.first <= start) from else hourTop + (r.first - start) / span * (hourBottom - hourTop)
            val b = if (r.last + 1 >= s.hours.end * 60) to else hourTop + (r.last + 1 - start) / span * (hourBottom - hourTop)
            canvas.drawRect(x, a, right, b, fill)
        }
    }

    /** 0…1: how much of the open card belongs to this day; two days share it while the finger is between them. */
    private fun cardShare(s: FrameState, c: Column): Float =
        (s.openness * (1 - abs(c.day + 0.5 - s.focus)).coerceIn(0.0, 1.0)).toFloat()

    private fun card(canvas: Canvas, s: FrameState, c: Column, height: Float, hourTop: Float, hourBottom: Float) {
        val share = cardShare(s, c)
        if (share <= 0.02f || c.width < 24) return
        val inset = Metrics.CARD_INSET * density
        val x = (c.x * density).toFloat() + inset
        val right = (c.right * density).toFloat() - inset
        val radius = Metrics.CARD_RADIUS * density
        val bottom = height - s.bottomInset - inset
        val alpha = (share * 255).toInt()
        val tint = s.highlights.tint(c.day)
        val shaded = c.day == s.today && s.todayStyle.background
        val surface = if (shaded) palette.todayCard else palette.card
        fill.color = ground(tint, shaded, isOff = false, card = true)
        fill.alpha = alpha
        canvas.drawRoundRect(x, inset, right, bottom, radius, radius, fill)
        if (s.timeSlots && s.shadeOffHours && s.working.isWorkDay(info(s.data, c.day).dow)) {
            fill.color = palette.tint(tint, if (shaded) Palette.mix(palette.off, surface, 0.5f) else palette.off)
            fill.alpha = alpha
            clip.rewind()
            clip.addRoundRect(x, inset, right, bottom, radius, radius, Path.Direction.CW)
            canvas.save()
            canvas.clipPath(clip)
            offHours(canvas, s, x, right, headerDp * density, bottom, hourTop, hourBottom)
            canvas.restore()
        }
        fill.alpha = 255
        if (c.day == s.today && s.todayStyle.border) return // its own outline takes the card's place
        stroke.color = palette.tertiary
        stroke.alpha = alpha / 2
        stroke.strokeWidth = density
        canvas.drawRoundRect(x, inset, right, bottom, radius, radius, stroke)
        stroke.alpha = 255
    }

    private fun todayOutline(canvas: Canvas, s: FrameState, height: Float) {
        val c = s.columns.firstOrNull { it.day == s.today } ?: return
        // Fades out over the last few dp, or it would blink while a slide squeezes the day.
        val alpha = (1 - (Metrics.TODAY_MIN - c.width) / 3).coerceIn(0.0, 1.0).toFloat()
        if (alpha == 0f) return
        val inset = Metrics.CARD_INSET * density
        val radius = min(Metrics.CARD_RADIUS, c.width.toFloat() / 3) * density
        todayBorder(canvas, (c.x * density).toFloat() + inset, inset, (c.right * density).toFloat() - inset, height - s.bottomInset - inset, radius, alpha)
    }

    // MARK: header

    private fun header(canvas: Canvas, s: FrameState, header: Float, densityZoom: Boolean) {
        val d = density
        val scale = headerDp / Metrics.HEADER
        val nameLine = 20 * d * scale
        val numberLine = 38 * d * scale
        val uniform = s.span.dayCount
        var labelEnd = Float.NEGATIVE_INFINITY
        // Wide labels first claim their room; the sparse ones only fill what's left.
        val claimed = s.columns.filter { it.width >= 15 }
        for (c in s.columns) {
            val i = info(s.data, c.day)
            val x = (c.x * d).toFloat()
            val w = (c.width * d).toFloat()
            val mid = x + w / 2
            val isToday = c.day == s.today
            when {
                c.width >= 44 -> {
                    val left = x + 10 * d
                    val name = if (c.width >= 150) "${i.full}, ${i.month}" else i.short
                    val button = cardShare(s, c).takeIf { c.width >= 100 } ?: 0f
                    canvas.label(cut(name, w - (14 + button * BUTTON_ROOM) * d, weekday), left, center(weekday, nameLine - 2 * d), weekday)
                    if (button > 0) summaryIcon(canvas, x + w - 26 * d, header * 0.52f, button)
                    val numberWidth = date.measureText(i.number)
                    if (isToday && s.todayStyle.badge) {
                        fill.color = palette.accent
                        val r = 8 * d
                        canvas.drawRoundRect(left - 5 * d, numberLine - 12 * d * scale, left + numberWidth + 5 * d, numberLine + 12 * d * scale, r, r, fill)
                    }
                    date.color = if (isToday) todayNumber(s.todayStyle, s.highlights.tint(c.day)) else palette.text
                    canvas.label(i.number, left, center(date, numberLine), date)
                }
                c.width >= 15 -> {
                    canvas.label(i.narrow, mid - weekday.measureText(i.narrow) / 2, center(weekday, nameLine), weekday)
                    val number = if (dateSmall.measureText("00") + 3 * d <= w) dateSmall else dateTight
                    val nw = number.measureText(i.number)
                    if (isToday && s.todayStyle.badge) {
                        fill.color = palette.accent
                        val half = min(w / 2 - 0.5f * d, max(nw / 2 + 4 * d, 11 * d))
                        canvas.drawRoundRect(mid - half, numberLine - 11 * d * scale, mid + half, numberLine + 11 * d * scale, 7 * d, 7 * d, fill)
                    }
                    number.color = if (isToday) todayNumber(s.todayStyle, s.highlights.tint(c.day)) else palette.text
                    canvas.label(i.number, mid - nw / 2, center(number, numberLine), number)
                }
                else -> {
                    if (isToday) {
                        fill.color = palette.accent
                        canvas.drawRoundRect(mid - 1.5f * d, header - 7 * d, mid + 1.5f * d, header - 2 * d, 1.5f * d, 1.5f * d, fill)
                    }
                    val isWeekStart = i.dow == DayOfWeek.MONDAY && c.width * 7 >= 26 && uniform <= 124
                    val text = if (i.isFirst) i.month else if (isWeekStart) i.number else null
                    if (text != null) {
                        val tw = sparse.measureText(text)
                        val left = if (i.isFirst) x + 2 * d else mid - tw / 2
                        val clear = left > labelEnd + 4 * d && left >= 0 && claimed.none { left + tw + 2 * d > it.x * d && left - 2 * d < it.right * d }
                        if (clear) {
                            canvas.label(text, left, center(sparse, if (i.isFirst) nameLine else numberLine), sparse)
                            labelEnd = left + tw
                        }
                    }
                }
            }
        }
        if (densityZoom) return
        stroke.color = palette.line
        stroke.strokeWidth = 1f
        canvas.drawLine(0f, header, s.columns.last().right.toFloat() * d, header, stroke)
    }

    // MARK: highlights and all-day bars

    private fun highlights(canvas: Canvas, s: FrameState, top: Float, bottom: Float, width: Float, labels: MutableList<PillRegion>) {
        val d = density
        val rows = s.highlights.rows(s.span.visibleDays)
        val first = s.columns.first().day
        val rowHeight = allDayRowDp * d
        val height = Metrics.ALL_DAY_BAR * textScale * d
        canvas.save()
        canvas.clipRect(0f, top - 2 * d, width, bottom)
        for (b in rows.bars) {
            val a = s.columns.getOrNull(b.firstDay - first) ?: continue
            val z = s.columns.getOrNull(b.lastDay - first) ?: continue
            val gap = min(3.0, a.width * 0.12)
            val x = ((a.x + gap) * d).toFloat()
            val right = ((z.right - gap) * d).toFloat()
            val y = top + b.row * rowHeight
            if (pill(canvas, b.highlight, x, y, right, y + height, width)) labels.add(PillRegion(b.highlight, x / d, y / d, right / d, (y + rowHeight) / d))
        }
        // More than fit: how many, where the last row has a free day wide enough to say it.
        val free = rows.hiddenDay?.let { s.columns.getOrNull(it - first) }
        val text = "+${rows.hidden}"
        val w = bar.measureText(text) + 14 * d
        if (free != null && free.width * d >= w) {
            val x = max(0f, (free.x * d).toFloat()) + 3 * d
            val y = top + (rows.count - 1) * rowHeight
            fill.color = palette.line
            canvas.drawRoundRect(x, y, x + w, y + height, 5 * d, 5 * d, fill)
            canvas.label(text, x + 7 * d, center(bar, y + height / 2), bar)
        }
        canvas.restore()
    }

    private fun allDay(canvas: Canvas, s: FrameState, bars: List<AllDayBar>, top: Float, bottom: Float, hits: MutableList<HitRegion>) {
        val d = density
        val first = s.columns.first().day
        canvas.save()
        canvas.clipRect(0f, top - 2 * d, canvas.width.toFloat(), bottom)
        for (b in bars) {
            if (b.row >= Metrics.ALL_DAY_MAX) continue
            val a = s.columns.getOrNull(b.firstDay - first) ?: continue
            val z = s.columns.getOrNull(b.lastDay - first) ?: continue
            val gap = min(3.0, a.width * 0.12)
            val x = ((a.x + gap) * d).toFloat()
            val right = ((z.right - gap) * d).toFloat()
            val y = top + b.row * allDayRowDp * d
            val y2 = y + Metrics.ALL_DAY_BAR * textScale * d
            val r = min(5 * d, (right - x) / 2)
            val w = right - x
            fill.color = if (w < 14 * d) b.event.color else eventFill(b.event.color)
            canvas.drawRoundRect(x, y, right, y2, r, r, fill)
            val textX = max(x, 0f) + 7 * d
            val label = cut(b.event.title, min(right, canvas.width.toFloat()) - textX - 5 * d, bar)
            if (label.isNotEmpty()) canvas.label(label, textX, center(bar, (y + y2) / 2), bar)
            if (w > 40 * d) hits.add(HitRegion(b.event, x / d, y / d, right / d, (y + allDayRowDp * d) / d))
        }
        canvas.restore()
    }

    // MARK: stacked days

    /** Row height follows the column's width without steps, so rows grow as the day slides open. */
    private fun rowHeight(width: Double, openWidth: Double): Float {
        val open = min(openWidth, 225.0)
        return when {
            width < 40 -> Metrics.TICK
            width < 64 -> lerp(Metrics.TICK, rowDp, ((width - 40) / 24).toFloat())
            width < 110 -> rowDp
            else -> lerp(rowDp, agendaRowDp, ((width - 110) / (open - 110)).toFloat().coerceIn(0f, 1f))
        }
    }

    private fun stackColumn(
        canvas: Canvas, s: FrameState, c: Column, x: Float, w: Float, top: Float, bottom: Float, bars: List<AllDayBar>, hits: MutableList<HitRegion>,
    ) {
        val d = density
        val day = s.data.day(c.day)
        val share = cardShare(s, c)
        val isOpen = c.day == s.openDay && s.openness > 0.5
        // All-day events beyond the three bar rows would vanish; the open day lists them first.
        val hidden = if (isOpen) bars.filter { it.row >= Metrics.ALL_DAY_MAX && c.day in it.firstDay..it.lastDay }.map { it.event } else emptyList()
        val events = hidden + day?.timed.orEmpty()
        if (events.isEmpty()) {
            if (share > 0.6f && s.data.isLoaded(c.day)) {
                small.alpha = ((share - 0.6f) / 0.4f * 255).toInt()
                val text = if (day?.allDay.isNullOrEmpty()) "No events" else "Nothing else"
                canvas.label(text, x + 14 * d, center(small, top + 20 * d), small)
                small.alpha = 255
            }
            return
        }
        val h = rowHeight(c.width, openWidth) * d
        val gap = (if (h < 12 * d) 2f else 3f) * d
        val inset = (min(3.0, c.width * 0.1) + share * 4).toFloat() * d
        val step = h + gap
        val area = bottom - top - 6 * d
        val scroll = if (isOpen) s.scroll * d else 0f
        if (isOpen) maxScroll = max(0f, (events.size * step - gap - area + 8 * d) / d)
        val fits = (area / step).toInt()
        val shown = if (isOpen || events.size <= fits) events.size else if (h >= 14 * d) max(0, fits - 1) else fits
        canvas.save()
        canvas.clipRect(x, top - 2 * d, x + w, bottom - Metrics.CARD_INSET * 2 * d)
        for (i in 0 until min(shown, events.size)) {
            val y = top + i * step - scroll
            if (y > bottom || y + h < top) continue
            row(canvas, s.data, events[i], x + inset, y, x + w - inset, y + h)
            if (isOpen) hits.add(HitRegion(events[i], x / d, max(y, top) / d, (x + w) / d, (y + step) / d))
        }
        if (shown < events.size && h >= 14 * d) {
            canvas.label(cut("+${events.size - shown} more", w - 10 * d, small), x + inset + 6 * d, center(small, top + shown * step + 9 * d), small)
        }
        canvas.restore()
    }

    // MARK: time slots

    private fun slotFrames(s: FrameState, day: Int, minSpan: Double, full: Boolean): List<TimedFrame> {
        val events = s.data.day(day) ?: return emptyList()
        return slots.getOrPut((day.toLong() shl 1) or (if (full) 1L else 0L)) {
            EventLayout.timedFrames(events, s.hours, s.data.indexer, minSpan)
        }
    }

    private fun slotColumn(
        canvas: Canvas, s: FrameState, c: Column, x: Float, w: Float, top: Float, bottom: Float, hits: MutableList<HitRegion>,
    ) {
        val d = density
        val height = bottom - top
        if (height <= 0) return
        val full = c.width >= 56
        val minHeight = (if (full) Metrics.MIN_BLOCK * textScale else 3f) * d
        val share = cardShare(s, c)
        val inset = (min(2.0, c.width * 0.1) + share * 3).toFloat() * d
        val inner = w - inset * 2
        for (f in slotFrames(s, c.day, ((minHeight + d) / height).toDouble(), full)) {
            val lane = inner / f.laneCount
            val left = x + inset + lane * f.lane
            val right = left + lane - (if (f.lane < f.laneCount - 1) 2 * d else 0f)
            val y = min(top + f.top.toFloat() * height, bottom - minHeight)
            val y2 = max(top + f.bottom.toFloat() * height - d, y + minHeight)
            if (right - left < 10 * d) {
                fill.color = Palette.mix(f.event.color, palette.canvas, 0.8f)
                canvas.drawRoundRect(left, y, right, y2, 2 * d, 2 * d, fill)
            } else {
                val r = min(Metrics.EVENT_RADIUS * d, (y2 - y) / 2)
                fill.color = eventFill(f.event.color)
                canvas.drawRoundRect(left, y, right, y2, r, r, fill)
                stripe(canvas, f.event.color, left, y, y2)
                if (c.width >= 56) block(canvas, s, f.event, left, y, right, y2)
            }
            if (c.day == s.openDay && s.openness > 0.5) {
                // A short block is a small target: let taps reach a little past it.
                val slop = max(0f, (36 * d - (y2 - y)) / 2)
                hits.add(HitRegion(f.event, left / d, (y - slop) / d, right / d, (y2 + slop) / d))
            }
        }
        if (c.day == s.today) nowLine(canvas, s, x, w, top, height)
    }

    private fun block(canvas: Canvas, s: FrameState, e: CalEvent, left: Float, top: Float, right: Float, bottom: Float) {
        val d = density
        val x = left + (Metrics.STRIPE + 5) * d
        val room = right - 4 * d - x
        val h = bottom - top
        val two = h >= 34 * d * textScale
        val first = if (two) top + 11 * d * textScale else (top + bottom) / 2
        val name = cut(e.title, room, title)
        if (name.isEmpty()) return
        canvas.label(name, x, center(title, first), title)
        if (two) {
            val t = if (room > 2 * timeWidth + 14 * d) "${time(s.data, e.start)} – ${time(s.data, e.end)}" else time(s.data, e.start)
            canvas.label(cut(t, room, small), x, center(small, first + 17 * d * textScale), small)
        } else if (name == e.title) {
            val used = title.measureText(name) + 8 * d
            if (room - used >= timeWidth) canvas.label(time(s.data, e.start), x + used, center(small, first), small)
        }
    }

    private companion object {
        /** What the open day's name leaves to the summary button, dp. */
        const val BUTTON_ROOM = 38f
    }

    private fun nowFraction(s: FrameState): Float? {
        val from = s.data.indexer.atHour(s.today, s.hours.start)
        val to = s.data.indexer.atHour(s.today, s.hours.end)
        return if (s.nowMillis in from..to) (s.nowMillis - from).toFloat() / (to - from) else null
    }

    private fun nowLine(canvas: Canvas, s: FrameState, x: Float, w: Float, top: Float, height: Float) {
        val y = top + (nowFraction(s) ?: return) * height
        fill.color = palette.now
        canvas.drawRect(x, y - density, x + w, y + density, fill)
        canvas.drawCircle(x + 1 * density, y, 4 * density, fill)
    }

    private fun hourStep(s: FrameState, height: Float): Int {
        val hours = s.hours.end - s.hours.start
        val perHour = height / density / hours
        return listOf(1, 2, 3, 6).first { it * perHour >= 30 * textScale || it == 6 }
    }

    private fun hourLines(canvas: Canvas, s: FrameState, top: Float, bottom: Float, width: Float) {
        val step = hourStep(s, bottom - top)
        stroke.color = palette.line
        stroke.strokeWidth = 1f
        for (h in s.hours.start..s.hours.end step step) {
            val y = top + (h - s.hours.start).toFloat() / (s.hours.end - s.hours.start) * (bottom - top)
            canvas.drawLine(0f, y, width, y, stroke)
        }
    }

    private fun gutter(canvas: Canvas, s: FrameState, header: Float, top: Float, bottom: Float, width: Float) {
        val step = hourStep(s, bottom - top)
        stroke.color = palette.line
        stroke.strokeWidth = 1f
        canvas.drawLine(width, 0f, width, canvas.height.toFloat(), stroke)
        canvas.drawLine(0f, header, width, header, stroke)
        val now = nowFraction(s)?.takeIf { s.today in s.span.visibleDays }?.let { top + it * (bottom - top) }
        for (h in s.hours.start..s.hours.end step step) {
            val y = top + (h - s.hours.start).toFloat() / (s.hours.end - s.hours.start) * (bottom - top)
            if (now != null && abs(now - y) < 11 * density * textScale) continue
            val text = hourFormat.format(LocalTime.of(h % 24, 0))
            canvas.label(text, width - 5 * density - hour.measureText(text), center(hour, y), hour)
        }
        if (now != null) {
            val text = nowFormat.format(Instant.ofEpochMilli(s.nowMillis).atZone(s.data.indexer.zone))
            hour.color = palette.now
            val w = hour.measureText(text)
            canvas.label(text, max(1 * density, width - 5 * density - w), center(hour, now), hour)
            hour.color = palette.tertiary
        }
    }
}
