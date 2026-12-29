package com.vuhpquang.calslide.core

import java.time.DayOfWeek

/** Work days and the hours worked on them (minutes since midnight, 30-minute steps). */
data class WorkingTime(val days: Set<DayOfWeek>, val start: Int, val end: Int) {
    fun isWorkDay(day: DayOfWeek): Boolean = day in days

    /** The minutes inside [visible] hours that fall outside working time, in order (up to two ranges). */
    fun offHourRanges(visible: HourRange): List<IntRange> {
        val lo = visible.start * 60
        val hi = visible.end * 60
        return buildList {
            if (lo < minOf(start, hi)) add(lo until minOf(start, hi))
            if (maxOf(end, lo) < hi) add(maxOf(end, lo) until hi)
        }
    }

    companion object {
        const val STEP = 30
        val STANDARD = WorkingTime(
            setOf(DayOfWeek.MONDAY, DayOfWeek.TUESDAY, DayOfWeek.WEDNESDAY, DayOfWeek.THURSDAY, DayOfWeek.FRIDAY),
            540, 1080,
        )

        fun sanitized(days: Set<DayOfWeek>, start: Int, end: Int): WorkingTime {
            val standard = STANDARD.copy(days = days)
            if (start < 0 || end > 1440) return standard
            val s = start / STEP * STEP
            val e = end / STEP * STEP
            return if (e > s) WorkingTime(days, s, e) else standard
        }
    }
}
