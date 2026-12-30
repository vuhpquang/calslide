package com.vuhpquang.calslide.core

/** The days a home-screen widget shows: [COUNT] in a row from [first], one of them [open]. */
data class WidgetDays(val first: Int, val open: Int) {
    val range: IntRange get() = first until first + COUNT

    /** [day] was touched. One that isn't here was touched in a size without arrows, which stays around [today]. */
    fun opening(day: Int, today: Int): WidgetDays = (if (day in range) this else around(today)).copy(open = day)

    fun paged(direction: Int) = WidgetDays(first + direction * COUNT, open + direction * COUNT)

    /** For the sizes without arrows: today has to be one of the days, or there is no way back to it. */
    fun reaching(today: Int): WidgetDays = if (today in range) this else around(today)

    /** dp per day: the open one takes what the others leave. */
    fun widths(width: Float): List<Float> {
        val closed = (width / 9).coerceIn(CLOSED, CLOSED_MOST)
        return range.map { if (it == open) width - closed * (COUNT - 1) else closed }
    }

    fun stored(today: Int): String = "$today $first $open"

    companion object {
        const val COUNT = 5
        private const val CLOSED = 40f
        private const val CLOSED_MOST = 64f

        fun around(today: Int) = WidgetDays(today - COUNT / 2, today)

        /** What was [stored] lasts until the day is over; then it is today again. */
        fun restored(text: String?, today: Int): WidgetDays {
            val (on, first, open) = text?.split(' ')?.mapNotNull(String::toIntOrNull)?.takeIf { it.size == 3 } ?: return around(today)
            return WidgetDays(first, open).takeIf { on == today && open in it.range } ?: around(today)
        }
    }
}

/** The three sizes: the next events of today; the days; the days with their title and arrows. */
enum class WidgetSize {
    Day, Strip, Full;

    companion object {
        /** In dp, the whole widget. */
        fun of(width: Float, height: Float): WidgetSize = when {
            width < 270 -> Day
            height < 260 -> Strip
            else -> Full
        }
    }
}

object WidgetList {
    /**
     * Which of a day's [count] events are written out when [room] of them fit, or [less] above the line that counts
     * the rest; [others] more are hidden elsewhere. The first [finished] are over: they make room before the coming ones do.
     */
    fun shown(count: Int, finished: Int, room: Int, less: Int, others: Boolean): IntRange {
        if (count <= room && !others) return 0 until count
        val fits = less.coerceIn(0, count)
        val from = minOf(finished, count - fits)
        return from until from + fits
    }

    /** When what the widget says stops being true: something today ends, or today does. */
    fun nextChange(now: Long, ends: List<Long>, midnight: Long): Long = minOf(ends.filter { it > now }.minOrNull() ?: midnight, midnight)
}
