package com.vuhpquang.calslide.core

import java.time.Instant
import java.time.format.DateTimeFormatter
import java.util.Locale

/** "Tue, 29 Dec 2026 · 09:30 – 10:00", "Fri, 11 Dec – Sun, 13 Dec 2026", … in the phone's zone and time format. */
object EventWhen {
    fun describe(e: CalEvent, indexer: DayIndexer, locale: Locale, is24Hour: Boolean): String {
        val day = DateTimeFormatter.ofPattern("EEE, d MMM", locale)
        val full = DateTimeFormatter.ofPattern("EEE, d MMM yyyy", locale)
        val time = DateTimeFormatter.ofPattern(if (is24Hour) "HH:mm" else "h:mm a", locale)
        val start = Instant.ofEpochMilli(e.start).atZone(indexer.zone)
        val end = Instant.ofEpochMilli(e.end).atZone(indexer.zone)
        val lastDay = Instant.ofEpochMilli(maxOf(e.end - 1, e.start)).atZone(indexer.zone).toLocalDate()
        val oneDay = start.toLocalDate() == lastDay
        return when {
            e.isAllDay && oneDay -> "${full.format(start)}\nAll day"
            e.isAllDay -> "${day.format(start)} – ${full.format(lastDay)}\nAll day"
            e.end <= e.start -> "${full.format(start)}\n${time.format(start)}"
            oneDay -> "${full.format(start)}\n${time.format(start)} – ${time.format(end)}"
            else -> "${day.format(start)}, ${time.format(start)} –\n${full.format(end)}, ${time.format(end)}"
        }
    }
}
