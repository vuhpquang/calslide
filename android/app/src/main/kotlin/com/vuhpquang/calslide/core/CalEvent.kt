package com.vuhpquang.calslide.core

/** One calendar as Android lists it. [color] is ARGB with full alpha. */
data class CalendarInfo(
    val id: Long,
    val title: String,
    val color: Int,
    val account: String,
)

/**
 * One occurrence of an event. Times are epoch milliseconds, [end] is exclusive. All-day events are already
 * moved from UTC to the local zone ([AllDay.localRange]).
 */
data class CalEvent(
    /** `eventId:begin`, so every occurrence of a recurring event has its own id. */
    val id: String,
    val eventId: Long,
    val calendarId: Long,
    val title: String,
    val start: Long,
    val end: Long,
    val isAllDay: Boolean,
    val color: Int = 0,
    val location: String? = null,
)
