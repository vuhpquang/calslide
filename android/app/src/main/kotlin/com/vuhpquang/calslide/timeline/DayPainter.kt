package com.vuhpquang.calslide.timeline

import android.graphics.Canvas
import android.graphics.Paint
import android.graphics.Path
import android.graphics.RectF
import android.graphics.Typeface
import android.text.TextPaint
import android.text.TextUtils
import androidx.core.graphics.PathParser
import com.vuhpquang.calslide.core.CalEvent
import com.vuhpquang.calslide.core.Highlight
import com.vuhpquang.calslide.core.HighlightColor
import com.vuhpquang.calslide.core.TodayStyle
import com.vuhpquang.calslide.data.CalendarData
import com.vuhpquang.calslide.ui.AppIcons
import com.vuhpquang.calslide.ui.theme.Palette
import java.time.DayOfWeek
import java.time.Instant
import java.time.format.DateTimeFormatter
import java.time.format.TextStyle
import java.util.Locale
import kotlin.math.max
import kotlin.math.min

/** An event as it was last drawn, in dp, for taps. */
class HitRegion(val event: CalEvent, val left: Float, val top: Float, val right: Float, val bottom: Float) {
    fun contains(x: Float, y: Float) = x in left..right && y in top..bottom
}

/** A highlight's label as it was last drawn, in dp. */
class PillRegion(val highlight: Highlight, val left: Float, val top: Float, val right: Float, val bottom: Float) {
    fun contains(x: Float, y: Float) = x in left..right && y in top..bottom
}

/** What every drawing of the days shares: type, truncation, and how an event, a highlight and the summary button look. */
abstract class DayPainter(
    protected val density: Float,
    fontScale: Float,
    protected val palette: Palette,
    protected val locale: Locale,
    is24Hour: Boolean,
) {
    private val sp = density * fontScale
    private val medium = Typeface.create(Typeface.DEFAULT, 600, false)
    protected val fill = Paint(Paint.ANTI_ALIAS_FLAG)
    protected val clip = Path()
    protected val stroke = Paint(Paint.ANTI_ALIAS_FLAG).apply { style = Paint.Style.STROKE }

    protected fun paint(size: Float, color: Int, bold: Boolean = false, tabular: Boolean = false) =
        TextPaint(Paint.ANTI_ALIAS_FLAG or Paint.SUBPIXEL_TEXT_FLAG).apply {
            textSize = size * sp
            this.color = color
            if (bold) typeface = medium
            if (tabular) fontFeatureSettings = "tnum"
        }

    protected val weekday = paint(12f, palette.secondary)
    protected val date = paint(20f, palette.text, bold = true)
    protected val dateSmall = paint(13f, palette.text, bold = true, tabular = true)
    protected val dateTight = paint(11f, palette.text, bold = true, tabular = true)
    protected val sparse = paint(11f, palette.secondary, tabular = true)
    protected val title = paint(13f, palette.text, bold = true)
    protected val small = paint(12f, palette.secondary, tabular = true)
    protected val hour = paint(11f, palette.tertiary, tabular = true)
    protected val bar = paint(12f, palette.text, bold = true)

    private val timeFormat = DateTimeFormatter.ofPattern(if (is24Hour) "HH:mm" else "h:mm a", locale)
    protected val hourFormat = DateTimeFormatter.ofPattern(if (is24Hour) "HH:mm" else "h a", locale)
    /** The now label drops AM/PM: the hours above and below it say which. */
    protected val nowFormat = DateTimeFormatter.ofPattern(if (is24Hour) "HH:mm" else "h:mm", locale)
    protected val timeWidth = small.measureText(if (is24Hour) "00:00" else "00:00 AM")

    /** Sizes that hold text grow with the user's font size; the rest stay put. */
    protected val textScale = max(1f, fontScale)
    protected val rowDp = Metrics.ROW * textScale
    protected val agendaRowDp = Metrics.AGENDA_ROW * textScale

    var hits: List<HitRegion> = emptyList()
        protected set
    /** The highlights' labels that can be read, and so tapped. */
    var pills: List<PillRegion> = emptyList()
        protected set
    /** The open day's summary button, in dp. */
    var summaryButton: RectF? = null
        protected set

    // MARK: caches

    protected class DayInfo(val narrow: String, val short: String, val full: String, val number: String, val month: String, val dow: DayOfWeek, val isFirst: Boolean)

    private val dayInfo = HashMap<Int, DayInfo>()
    private val fills = HashMap<Int, Int>()
    private val times = HashMap<Long, String>()
    private val cuts = HashMap<Long, String>()
    private var revision = -1

    /** Before each frame: drops what [data] made stale. True when it is another revision. */
    protected fun refresh(data: CalendarData): Boolean {
        if (cuts.size > 12_000) cuts.clear()
        if (revision == data.revision) return false
        times.clear()
        if (cuts.size > 6000) cuts.clear()
        revision = data.revision
        return true
    }

    protected fun info(data: CalendarData, day: Int): DayInfo = dayInfo.getOrPut(day) {
        val d = data.indexer.date(day)
        DayInfo(
            d.dayOfWeek.getDisplayName(TextStyle.NARROW, locale), d.dayOfWeek.getDisplayName(TextStyle.SHORT, locale),
            d.dayOfWeek.getDisplayName(TextStyle.FULL, locale).replaceFirstChar { it.titlecase(locale) },
            d.dayOfMonth.toString(), d.month.getDisplayName(TextStyle.SHORT_STANDALONE, locale), d.dayOfWeek, d.dayOfMonth == 1,
        )
    }

    protected fun eventFill(color: Int) = fills.getOrPut(color) { palette.eventFill(color) }

    protected fun time(data: CalendarData, millis: Long): String = times.getOrPut(millis) {
        timeFormat.format(Instant.ofEpochMilli(millis).atZone(data.indexer.zone))
    }

    /** [s] cut to [width] px with an ellipsis; "" when fewer than three characters would be left. */
    protected fun cut(s: String, width: Float, paint: TextPaint): String {
        if (width <= 0) return ""
        val bucket = (width / (2 * density)).toInt()
        val key = (s.hashCode().toLong() shl 32) or ((bucket shl 3) or paintId(paint)).toLong()
        return cuts.getOrPut(key) {
            val w = bucket * 2 * density
            if (paint.measureText(s) <= w) s else {
                val short = TextUtils.ellipsize(s, paint, w, TextUtils.TruncateAt.END).toString()
                if (short.length < 4) "" else short
            }
        }
    }

    private fun paintId(paint: TextPaint) = when (paint) {
        title -> 1
        bar -> 2
        small -> 3
        else -> 0
    }

    protected fun Canvas.label(s: String, x: Float, baseline: Float, paint: Paint) = drawText(s, x, baseline, paint)
    protected fun center(paint: Paint, y: Float) = y - (paint.ascent() + paint.descent()) / 2

    /** Today's number: on its badge, or in the accent on the day's own ground. */
    protected fun todayNumber(style: TodayStyle, tint: HighlightColor?): Int = if (style.badge) palette.onAccent else palette.todayText(tint)

    /** The outline round today, whether it is open or not. */
    protected fun todayBorder(canvas: Canvas, left: Float, top: Float, right: Float, bottom: Float, radius: Float, alpha: Float = 1f) {
        stroke.color = palette.accent
        stroke.alpha = (alpha * 255).toInt()
        stroke.strokeWidth = Metrics.TODAY_BORDER * density
        canvas.drawRoundRect(left, top, right, bottom, radius, radius, stroke)
        stroke.alpha = 255
    }

    /** The ground of a day: a day off or [shaded] today, and a highlight's tint over either. On the open [card] only today and the tint show. */
    protected fun ground(tint: HighlightColor?, shaded: Boolean, isOff: Boolean, card: Boolean = false): Int = palette.tint(
        tint,
        when {
            card -> if (shaded) palette.todayCard else palette.card
            isOff && shaded -> Palette.mix(palette.off, palette.todayWash, 0.5f)
            isOff -> palette.off
            else -> if (shaded) palette.todayWash else palette.canvas
        },
    )

    // MARK: the summary button

    private val ribbon = PathParser.createPathFromPathData(AppIcons.RIBBON).apply { fillType = Path.FillType.EVEN_ODD }

    /** Opens the day's summary: on the open day only, and gone with it. Centre in px. */
    protected fun summaryIcon(canvas: Canvas, x: Float, y: Float, share: Float) {
        fill.color = palette.accent
        fill.alpha = (share * 255).toInt()
        canvas.save()
        canvas.translate(x - 12 * density, y - 12 * density)
        canvas.scale(density, density)
        canvas.drawPath(ribbon, fill)
        canvas.restore()
        fill.alpha = 255
        if (share > 0.5f) summaryButton = RectF(x / density - 24, y / density - 24, x / density + 24, y / density + 24)
    }

    // MARK: highlights

    /** The Mac's label: the highlight's colour along the leading edge of a tint of it. In px; a sliver has only the colour. */
    protected fun pill(canvas: Canvas, h: Highlight, x: Float, y: Float, right: Float, bottom: Float, visibleRight: Float): Boolean {
        val d = density
        val w = right - x
        val r = min(5 * d, w / 2)
        val color = palette.highlight(h.color)
        fill.color = if (w < 8 * d) color else palette.pill(h.color)
        canvas.drawRoundRect(x, y, right, bottom, r, r, fill)
        if (w < 8 * d) return false
        fill.color = color
        canvas.save()
        canvas.clipRect(x, y, x + Metrics.STRIPE * d, bottom)
        canvas.drawRoundRect(x, y, x + 4 * r, bottom, r, r, fill)
        canvas.restore()
        val textX = max(x, 0f) + 9 * d
        val label = cut(h.label, min(right, visibleRight) - textX - 5 * d, bar)
        if (label.isNotEmpty()) canvas.label(label, textX, center(bar, (y + bottom) / 2), bar)
        return label.isNotEmpty()
    }

    // MARK: events

    protected fun lerp(a: Float, b: Float, t: Float) = a + (b - a) * t

    protected fun row(canvas: Canvas, data: CalendarData, e: CalEvent, left: Float, top: Float, right: Float, bottom: Float) {
        val d = density
        val h = bottom - top
        val w = right - left
        if (h < 10 * d || w < 26 * d) {
            fill.color = e.color
            canvas.drawRoundRect(left, top, right, bottom, 2 * d, 2 * d, fill)
            return
        }
        // Solid tick → tinted row as it grows.
        val t = ((h / d - 10) / 8).coerceIn(0f, 1f)
        val radius = Metrics.EVENT_RADIUS * d
        fill.color = if (t >= 1f) eventFill(e.color) else Palette.mix(eventFill(e.color), e.color, t)
        canvas.drawRoundRect(left, top, right, bottom, radius, radius, fill)
        stripe(canvas, e.color, left, top, bottom)
        if (h < 17 * d) return
        // Where the dot would leave no room for the name, the name wins.
        val overlap = !e.isAllDay && w >= 56 * d && data.overlaps(e)
        val textEnd = right - (if (overlap) 14 else 5) * d
        val middle = (top + bottom) / 2
        var x = left + (Metrics.STRIPE + 7) * d
        val tall = h >= 40 * d * textScale
        if (w >= 130 * d) {
            val start = if (e.isAllDay) "All day" else time(data, e.start)
            if (tall && !e.isAllDay && e.end > e.start) {
                canvas.label(start, x, center(small, middle - 9 * d * textScale), small)
                small.color = palette.tertiary
                canvas.label(time(data, e.end), x, center(small, middle + 9 * d * textScale), small)
                small.color = palette.secondary
            } else canvas.label(start, x, center(small, middle), small)
            x += (if (e.isAllDay) small.measureText(start) else timeWidth) + 9 * d
        }
        val place = if (tall) e.location else null
        val name = cut(e.title, textEnd - x, title)
        if (name.isNotEmpty()) canvas.label(name, x, center(title, if (place != null) middle - 9 * d * textScale else middle), title)
        if (place != null) canvas.label(cut(place, textEnd - x, small), x, center(small, middle + 9 * d * textScale), small)
        if (overlap) {
            fill.color = palette.now
            canvas.drawCircle(right - 8 * d, if (tall) top + 10 * d else middle, 3 * d, fill)
        }
    }

    /** The calendar's colour along the leading edge, following the row's rounded corners. */
    protected fun stripe(canvas: Canvas, color: Int, left: Float, top: Float, bottom: Float) {
        val r = Metrics.EVENT_RADIUS * density
        fill.color = color
        canvas.save()
        canvas.clipRect(left, top, left + Metrics.STRIPE * density, bottom)
        canvas.drawRoundRect(left, top, left + 4 * r, bottom, r, r, fill)
        canvas.restore()
    }
}
