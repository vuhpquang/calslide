package com.vuhpquang.calslide.core

/** A day's events. [timed] is sorted: start ascending, longer first. */
class DayEvents(val day: Int, val allDay: List<CalEvent>, timed: List<CalEvent>) {
    val timed: List<CalEvent> = timed.sortedWith(ORDER)

    companion object {
        val ORDER: Comparator<CalEvent> =
            compareBy<CalEvent> { it.start }.thenByDescending { it.end }.thenBy { it.id }
    }
}

/** [top] / [bottom] are 0…1 of the hour range, clipped. */
data class TimedFrame(val event: CalEvent, val top: Double, val bottom: Double, val lane: Int, val laneCount: Int)

data class AllDayBar(val event: CalEvent, val firstDay: Int, val lastDay: Int, val row: Int)

object EventLayout {
    /** Last instant that counts as part of an event (end is exclusive; zero-length = its start). */
    private fun lastInstant(e: CalEvent): Long = if (e.end > e.start) e.end - 1 else e.start

    fun bucket(events: List<CalEvent>, days: IntRange, indexer: DayIndexer): Map<Int, DayEvents> {
        val allDay = HashMap<Int, MutableList<CalEvent>>()
        val timed = HashMap<Int, MutableList<CalEvent>>()
        val from = indexer.startOfDay(days.first)
        val to = indexer.startOfDay(days.last + 1)
        for (e in events) {
            val last = lastInstant(e)
            if (e.start >= to || last < from) continue
            val a = maxOf(indexer.index(e.start), days.first)
            val b = minOf(indexer.index(last), days.last)
            for (d in a..b) (if (e.isAllDay) allDay else timed).getOrPut(d) { ArrayList() }.add(e)
        }
        return (allDay.keys + timed.keys).associateWith { d ->
            DayEvents(d, allDay[d].orEmpty().sortedWith(DayEvents.ORDER), timed[d].orEmpty())
        }
    }

    /**
     * Time-slot frames. [minSpan] (a fraction of the hour range) is the shortest height a block is *drawn* at:
     * lanes are assigned on `max(end, start + minSpan)`, so short events close together get their own lanes
     * instead of painting over each other. `top` / `bottom` stay the real extent.
     */
    fun timedFrames(day: DayEvents, hours: HourRange, indexer: DayIndexer, minSpan: Double = 0.0): List<TimedFrame> {
        val rangeStart = indexer.atHour(day.day, hours.start)
        val span = (indexer.atHour(day.day, hours.end) - rangeStart).toDouble()
        if (span <= 0) return emptyList()

        class Visible(val event: CalEvent, val start: Double, val end: Double, val laneEnd: Double)
        val visible = ArrayList<Visible>()
        for (e in day.timed) {
            val s = (e.start - rangeStart) / span
            val en = (maxOf(e.end, e.start) - rangeStart) / span
            if (s >= 1) continue
            if (if (e.end > e.start) en <= 0 else s < 0) continue
            val top = s.coerceIn(0.0, 1.0)
            val bottom = en.coerceIn(0.0, 1.0)
            visible.add(Visible(e, top, bottom, maxOf(bottom, top + minSpan)))
        }

        val frames = ArrayList<TimedFrame>(visible.size)
        val laneEnds = ArrayList<Double>()
        val lanes = ArrayList<Int>()
        var clusterStart = 0
        var clusterEnd = Double.NEGATIVE_INFINITY

        fun flush(upTo: Int) {
            for (i in clusterStart until upTo) {
                val v = visible[i]
                frames.add(TimedFrame(v.event, v.start, v.end, lanes[i - clusterStart], laneEnds.size))
            }
        }
        visible.forEachIndexed { i, v ->
            if (v.start >= clusterEnd) { // touching ends a cluster: end is exclusive
                flush(i)
                clusterStart = i
                laneEnds.clear()
                lanes.clear()
                clusterEnd = Double.NEGATIVE_INFINITY
            }
            val free = laneEnds.indexOfFirst { it <= v.start }
            if (free >= 0) {
                laneEnds[free] = v.laneEnd
                lanes.add(free)
            } else {
                laneEnds.add(v.laneEnd)
                lanes.add(laneEnds.size - 1)
            }
            clusterEnd = maxOf(clusterEnd, v.laneEnd)
        }
        flush(visible.size)
        return frames
    }

    /** Ids of timed events that overlap another one. Touching is not an overlap; zero-length events are ignored. */
    fun overlapping(events: List<CalEvent>): Set<String> {
        val keys = events.filter { !it.isAllDay && it.end > it.start }.sortedBy { it.start }
        val out = HashSet<String>()
        var maxEnd = Long.MIN_VALUE
        keys.forEachIndexed { i, e ->
            if (maxEnd > e.start) out.add(e.id)
            if (i + 1 < keys.size && keys[i + 1].start < e.end) out.add(e.id)
            maxEnd = maxOf(maxEnd, e.end)
        }
        return out
    }

    fun allDayRows(events: List<CalEvent>, visible: IntRange, indexer: DayIndexer): List<AllDayBar> {
        class Span(val event: CalEvent, val first: Int, val last: Int)
        val spans = events.filter { it.isAllDay }.map { e ->
            val first = indexer.index(e.start)
            Span(e, first, maxOf(first, indexer.index(lastInstant(e))))
        }.filter { it.last >= visible.first && it.first <= visible.last }
            .sortedWith(compareBy<Span> { it.first }.thenByDescending { it.last }.thenBy { it.event.id })
        val rowEnds = ArrayList<Int>()
        return spans.map { s ->
            val first = maxOf(s.first, visible.first)
            val last = minOf(s.last, visible.last)
            var row = rowEnds.indexOfFirst { it < first }
            if (row >= 0) rowEnds[row] = last else {
                rowEnds.add(last)
                row = rowEnds.size - 1
            }
            AllDayBar(s.event, first, last, row)
        }
    }

    /** Busy hours in a day: the union of its timed events, so overlaps don't count twice. */
    fun busyHours(day: DayEvents, indexer: DayIndexer): Float {
        val from = indexer.startOfDay(day.day)
        val to = indexer.startOfDay(day.day + 1)
        var total = 0L
        var reach = from
        for (e in day.timed) {
            val s = maxOf(e.start, reach)
            val en = minOf(e.end, to)
            if (en > s) {
                total += en - s
                reach = en
            }
        }
        return total / 3_600_000f
    }
}
