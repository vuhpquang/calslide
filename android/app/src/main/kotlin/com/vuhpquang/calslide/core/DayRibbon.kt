package com.vuhpquang.calslide.core

import java.time.Instant

/** A whole day as one band from midnight to midnight: its events as blocks, so free time reads as empty space. */
object DayRibbon {
    /** [from] and [to] are 0…1 of the day; events that overlap share the height in [lanes]. */
    data class Block(val item: DaySummary.Item, val from: Double, val to: Double, val lane: Int, val lanes: Int)

    /** [minSpan] is the shortest block drawn, as a share of the day. */
    fun blocks(summary: DaySummary, minSpan: Double, indexer: DayIndexer): List<Block> {
        val items = summary.schedule.filterIsInstance<DaySummary.Item>().associateBy { it.event.id }
        val day = DayEvents(summary.day, emptyList(), items.values.map { it.event })
        return EventLayout.timedFrames(day, HourRange.ALL, indexer, minSpan).mapNotNull { f ->
            val item = items[f.event.id] ?: return@mapNotNull null
            val from = fraction(summary.day, item.start, indexer)
            Block(item, from, maxOf(from, fraction(summary.day, item.end, indexer)), f.lane, f.laneCount)
        }
    }

    /** Where an instant is in the day, by the clock: noon is the middle also on the day the clocks change. */
    fun fraction(day: Int, millis: Long, indexer: DayIndexer): Double = when {
        millis <= indexer.startOfDay(day) -> 0.0
        millis >= indexer.startOfDay(day + 1) -> 1.0
        else -> Instant.ofEpochMilli(millis).atZone(indexer.zone).toLocalTime().toSecondOfDay() / 86_400.0
    }
}
