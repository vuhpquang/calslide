package com.vuhpquang.calslide.core

import kotlin.math.roundToInt

/** What is in one day: how busy and how free it is, and the lists a summary shows. Built from loaded events. */
class DaySummary(
    val day: Int,
    /** In start order. */
    val allDay: List<Item>,
    /** Timed events in start order, longer first, with the free gaps between them; no gaps on a day off. */
    val schedule: List<Entry>,
    /** Events per calendar, most first, then by title. */
    val byCalendar: List<CalendarCount>,
    /** The timed events' union inside the day: overlaps count once. */
    val busyMinutes: Int,
    /** Working time that no event takes; null on a day off. */
    val freeWorkMinutes: Int?,
    val eventCount: Int,
) {
    sealed interface Entry {
        val start: Long
        val end: Long
    }

    /** An event, [start] and [end] cut to the day. */
    data class Item(
        val event: CalEvent,
        val calendar: CalendarInfo?,
        override val start: Long,
        override val end: Long,
        val continuesBefore: Boolean,
        val continuesAfter: Boolean,
        /** For an all-day event, which of its [dayCount] days this is, from 1. */
        val dayNumber: Int = 1,
        val dayCount: Int = 1,
    ) : Entry {
        val isSpanning: Boolean get() = dayCount > 1
    }

    /** Working time without an event, at least [MIN_GAP] minutes. */
    data class Free(override val start: Long, override val end: Long) : Entry

    data class CalendarCount(val calendar: CalendarInfo, val count: Int)

    val isEmpty: Boolean get() = eventCount == 0

    companion object {
        const val MIN_GAP = 30
        private const val MINUTE = 60_000L

        fun make(day: Int, events: List<CalEvent>, calendars: List<CalendarInfo>, working: WorkingTime, isWorkDay: Boolean, indexer: DayIndexer): DaySummary {
            val dayStart = indexer.startOfDay(day)
            val dayEnd = indexer.startOfDay(day + 1)
            val info = calendars.associateBy { it.id }
            val here = EventLayout.bucket(events, day..day, indexer)[day]

            val allDay = here?.allDay.orEmpty().map { e ->
                val first = indexer.index(e.start)
                val last = maxOf(first, indexer.index(e.end - 1))
                Item(
                    e, info[e.calendarId], dayStart, dayEnd, continuesBefore = first < day, continuesAfter = last > day,
                    dayNumber = day - first + 1, dayCount = last - first + 1,
                )
            }
            val timed = here?.timed.orEmpty().map { e ->
                val start = maxOf(e.start, dayStart)
                Item(
                    e, info[e.calendarId], start, maxOf(minOf(e.end, dayEnd), start), continuesBefore = e.start < dayStart, continuesAfter = e.end > dayEnd,
                )
            }.sortedWith(compareBy<Item> { it.start }.thenByDescending { it.end }.thenBy { it.event.id })

            val busy = ArrayList<Free>() // the same shape: a stretch of the day
            for (i in timed) {
                if (i.end <= i.start) continue
                val last = busy.lastOrNull()
                if (last == null || i.start > last.end) busy.add(Free(i.start, i.end))
                else if (i.end > last.end) busy[busy.size - 1] = last.copy(end = i.end)
            }

            var freeWork: Int? = null
            var gaps = emptyList<Free>()
            if (isWorkDay) {
                val from = indexer.atMinute(day, working.start)
                val to = maxOf(from, indexer.atMinute(day, working.end))
                val inside = busy.map { Free(maxOf(it.start, from), minOf(it.end, to)) }.filter { it.end > it.start }
                freeWork = minutes(to - from - inside.sumOf { it.end - it.start })
                // Without an event in working hours the free time says it all; one gap from 9 to 6 adds nothing.
                if (inside.isNotEmpty()) {
                    val edges = listOf(from) + inside.flatMap { listOf(it.start, it.end) } + to
                    gaps = edges.chunked(2) { (a, b) -> Free(a, b) }.filter { it.end - it.start >= MIN_GAP * MINUTE }
                }
            }

            val items = allDay + timed
            return DaySummary(
                day, allDay,
                schedule = (timed + gaps).sortedBy { it.start }, // stable: an event before a gap
                byCalendar = items.mapNotNull { it.calendar }.groupingBy { it }.eachCount().map { CalendarCount(it.key, it.value) }
                    .sortedWith(compareByDescending<CalendarCount> { it.count }.thenBy { it.calendar.title }.thenBy { it.calendar.id }),
                busyMinutes = minutes(busy.sumOf { it.end - it.start }), freeWorkMinutes = freeWork, eventCount = items.size,
            )
        }

        private fun minutes(millis: Long): Int = (millis / MINUTE.toDouble()).roundToInt()
    }
}

/** "4 h 30 min", "3 h", "45 min". */
object DurationText {
    fun of(minutes: Int): String {
        val h = minutes / 60
        val m = minutes % 60
        return if (h > 0 && m > 0) "$h h $m min" else if (h > 0) "$h h" else "$m min"
    }
}
