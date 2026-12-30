package com.vuhpquang.calslide.core

import java.time.Instant
import java.time.LocalTime
import java.time.ZoneId
import java.time.format.DateTimeFormatter
import java.util.Locale

/** Times of day the way the phone writes them. */
class TimeText(locale: Locale, private val is24Hour: Boolean, private val zone: ZoneId) {
    private val full = DateTimeFormatter.ofPattern(if (is24Hour) "HH:mm" else "h:mm a", locale)
    private val short = DateTimeFormatter.ofPattern(if (is24Hour) "HH:mm" else "h:mm", locale)
    private val hours = DateTimeFormatter.ofPattern(if (is24Hour) "HH:mm" else "h a", locale)

    fun time(millis: Long): String = full.format(at(millis))

    /** Without AM or PM, for where the day says which. */
    fun bare(millis: Long): String = short.format(at(millis))

    /** "9:45 – 11:00 AM": the half of the day once when both ends share it. A moment is a single time. */
    fun range(start: Long, end: Long): String {
        if (end <= start) return time(start)
        val a = at(start)
        val b = at(end)
        val sameHalf = !is24Hour && a.toLocalDate() == b.toLocalDate() && (a.hour < 12) == (b.hour < 12)
        return "${(if (sameHalf) short else full).format(a)} – ${full.format(b)}"
    }

    /** "6 AM" or "06:00". */
    fun hour(hour: Int): String = hours.format(LocalTime.of(hour % 24, 0))

    private fun at(millis: Long) = Instant.ofEpochMilli(millis).atZone(zone)
}
