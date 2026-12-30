package com.vuhpquang.calslide.core

import java.time.temporal.TemporalAdjusters
import kotlin.math.ceil
import kotlin.math.floor

/** The visible window of the timeline, in fractional day indices. */
data class TimeSpan(val start: Double, val dayCount: Double) {
    val end: Double get() = start + dayCount

    /** Days touched by the span, at least one. */
    val visibleDays: IntRange
        get() {
            val first = floor(start).toInt()
            return first..maxOf(first, ceil(end).toInt() - 1)
        }

    fun zoomed(factor: Double, anchor: Double): TimeSpan = resized(dayCount * factor, anchor)

    /** A new length, keeping the date at [anchor] (0…1 of the width) where it is. */
    fun resized(days: Double, anchor: Double): TimeSpan {
        val a = anchor.coerceIn(0.0, 1.0)
        val count = days.coerceIn(MIN_DAYS, MAX_DAYS)
        val anchorDate = start + a * dayCount
        return TimeSpan(anchorDate - a * count, count)
    }

    fun panned(days: Double): TimeSpan = copy(start = start + days)

    fun paged(direction: Int): TimeSpan = panned(direction * dayCount)

    fun centered(day: Int): TimeSpan = copy(start = day + 0.5 - dayCount / 2)

    /** Whole days, so a column never rests cut in half. */
    fun aligned(): TimeSpan = copy(start = Math.round(start).toDouble())

    /** [aligned], and [day] is among the days even when rounding would have left it just outside. */
    fun restingOn(day: Int): TimeSpan = aligned().let {
        when {
            day < it.start -> it.copy(start = day.toDouble())
            day + 1 > it.end -> it.copy(start = Math.ceil(day + 1 - dayCount))
            else -> it
        }
    }

    companion object {
        const val MIN_DAYS = 7.0
        const val MAX_DAYS = 366.0

        fun month(day: Int, indexer: DayIndexer): TimeSpan {
            val date = indexer.date(day)
            val first = date.with(TemporalAdjusters.firstDayOfMonth())
            return TimeSpan(indexer.index(first).toDouble(), date.lengthOfMonth().toDouble())
        }
    }
}
