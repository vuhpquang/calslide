package com.vuhpquang.calslide.core

/** The hours time slots show: inside 0…24 and at least [MINIMUM] long. */
data class HourRange(val start: Int, val end: Int) {
    val startOptions: List<Int> get() = (0..maxOf(end - MINIMUM, 0)).toList()
    val endOptions: List<Int> get() = (minOf(start + MINIMUM, 24)..24).toList()

    fun withStart(hour: Int): HourRange {
        val s = hour.coerceIn(0, 24 - MINIMUM)
        return HourRange(s, maxOf(end, s + MINIMUM))
    }

    fun withEnd(hour: Int): HourRange {
        val e = hour.coerceIn(MINIMUM, 24)
        return HourRange(minOf(start, e - MINIMUM), e)
    }

    companion object {
        const val MINIMUM = 4
        val ALL = HourRange(0, 24)

        fun sanitized(start: Int, end: Int): HourRange {
            var s = start.coerceIn(0, 23)
            var e = end.coerceIn(1, 24)
            if (e <= s) e = s + 1
            if (e - s < MINIMUM) {
                e = minOf(s + MINIMUM, 24)
                s = e - MINIMUM
            }
            return HourRange(s, e)
        }
    }
}
