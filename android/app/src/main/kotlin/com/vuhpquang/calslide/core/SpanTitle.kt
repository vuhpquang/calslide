package com.vuhpquang.calslide.core

import java.time.format.DateTimeFormatter
import java.util.Locale
import kotlin.math.floor
import kotlin.math.roundToInt

/** "December 2026"; "2026" at year zoom; "Nov – Dec 2026" when a span shorter than a month crosses one. */
object SpanTitle {
    private const val YEAR_THRESHOLD = 120.0
    private const val RANGE_THRESHOLD = 28.0

    /**
     * [openDay] names the month of a month-sized span, so the title matches the day being read. [short] leaves the first
     * year out at New Year ("Dec – Jan 2027"), for a toolbar without room for both.
     */
    fun make(span: TimeSpan, indexer: DayIndexer, locale: Locale = Locale.getDefault(), openDay: Int? = null, short: Boolean = false): String {
        if (span.dayCount > YEAR_THRESHOLD) {
            val first = indexer.date(floor(span.start).toInt()).year
            val last = indexer.date(floor(span.end - 0.001).toInt()).year
            return if (first == last) "$first" else "$first–$last"
        }
        if (span.dayCount < RANGE_THRESHOLD) {
            // Days at least half visible; a sliver of the next month doesn't count.
            val a = indexer.date(span.start.roundToInt())
            val b = indexer.date(maxOf(span.start.roundToInt(), span.end.roundToInt() - 1))
            if (a.year != b.year || a.month != b.month) {
                val withYear = DateTimeFormatter.ofPattern("LLL yyyy", locale)
                val from = if (a.year == b.year || short) DateTimeFormatter.ofPattern("LLL", locale) else withYear
                return "${from.format(a)} – ${withYear.format(b)}"
            }
        }
        val middle = openDay ?: floor(span.start + span.dayCount / 2).toInt()
        return DateTimeFormatter.ofPattern("LLLL yyyy", locale).format(indexer.date(middle))
            .replaceFirstChar { it.titlecase(locale) }
    }
}
