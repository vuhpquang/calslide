package com.vuhpquang.calslide.data

import android.Manifest
import android.content.ContentUris
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.database.ContentObserver
import android.database.Cursor
import android.net.Uri
import android.os.Handler
import android.os.Looper
import android.provider.CalendarContract
import com.vuhpquang.calslide.core.AllDay
import com.vuhpquang.calslide.core.CalEvent
import com.vuhpquang.calslide.core.CalendarInfo
import com.vuhpquang.calslide.core.DayIndexer

/** What the details sheet adds to an event. */
data class EventDetails(
    val notes: String?,
    val people: List<String>,
    val repeats: String?,
)

/** A calendar plus whether Android itself shows it (the default until the user chooses here). */
data class ProviderCalendar(val info: CalendarInfo, val visibleInAndroid: Boolean)

/**
 * The only file that may touch Android's calendar storage, and it only reads: `ReadOnlyTest` bans every write call
 * here and any use of the provider elsewhere.
 */
class CalendarProvider(private val context: Context) {
    private val resolver = context.contentResolver

    val granted: Boolean
        get() = context.checkSelfPermission(Manifest.permission.READ_CALENDAR) == PackageManager.PERMISSION_GRANTED

    fun calendars(): List<ProviderCalendar> {
        if (!granted) return emptyList()
        val columns = arrayOf(
            CalendarContract.Calendars._ID, CalendarContract.Calendars.CALENDAR_DISPLAY_NAME,
            CalendarContract.Calendars.CALENDAR_COLOR, CalendarContract.Calendars.ACCOUNT_NAME,
            CalendarContract.Calendars.ACCOUNT_TYPE, CalendarContract.Calendars.VISIBLE,
        )
        return read(CalendarContract.Calendars.CONTENT_URI, columns) { c ->
            val local = c.getString(4) == CalendarContract.ACCOUNT_TYPE_LOCAL
            ProviderCalendar(
                CalendarInfo(
                    id = c.getLong(0),
                    title = c.getString(1)?.ifBlank { null } ?: "Calendar",
                    color = opaque(c.getInt(2)),
                    account = if (local) "On this device" else c.getString(3).orEmpty(),
                ),
                visibleInAndroid = c.isNull(5) || c.getInt(5) != 0,
            )
        }.sortedWith(compareBy<ProviderCalendar> { it.info.account.lowercase() }.thenBy { it.info.title.lowercase() })
    }

    /** Every occurrence touching `from until to` (recurring events are expanded by Android). */
    fun instances(from: Long, to: Long, indexer: DayIndexer): List<CalEvent> {
        if (!granted) return emptyList()
        // All-day events live in UTC, up to 14 h away from the local day: ask a day wider on both sides.
        val uri = CalendarContract.Instances.CONTENT_URI.buildUpon().also {
            ContentUris.appendId(it, from - DAY_MS)
            ContentUris.appendId(it, to + DAY_MS)
        }.build()
        val columns = arrayOf(
            CalendarContract.Instances.EVENT_ID, CalendarContract.Instances.BEGIN, CalendarContract.Instances.END,
            CalendarContract.Instances.TITLE, CalendarContract.Instances.ALL_DAY, CalendarContract.Instances.CALENDAR_ID,
            CalendarContract.Instances.DISPLAY_COLOR, CalendarContract.Instances.EVENT_LOCATION, CalendarContract.Instances.STATUS,
        )
        return read(uri, columns) { c ->
            if (!c.isNull(8) && c.getInt(8) == CalendarContract.Instances.STATUS_CANCELED) return@read null
            val eventId = c.getLong(0)
            val begin = c.getLong(1)
            val allDay = c.getInt(4) != 0
            val (start, end) = if (allDay) AllDay.localRange(begin, c.getLong(2), indexer) else begin to maxOf(begin, c.getLong(2))
            CalEvent(
                id = "$eventId:$begin", eventId = eventId, calendarId = c.getLong(5),
                title = c.getString(3)?.trim()?.ifEmpty { null } ?: "No title",
                start = start, end = end, isAllDay = allDay, color = opaque(c.getInt(6)),
                location = c.getString(7)?.trim()?.ifEmpty { null },
            )
        }.filter { it.start < to && it.end >= from }
    }

    fun details(event: CalEvent): EventDetails {
        if (!granted) return EventDetails(null, emptyList(), null)
        var notes: String? = null
        var rule: String? = null
        read(
            ContentUris.withAppendedId(CalendarContract.Events.CONTENT_URI, event.eventId),
            arrayOf(CalendarContract.Events.DESCRIPTION, CalendarContract.Events.RRULE),
        ) { c ->
            notes = c.getString(0)
            rule = c.getString(1)
        }
        val people = read(
            CalendarContract.Attendees.CONTENT_URI,
            arrayOf(CalendarContract.Attendees.ATTENDEE_NAME, CalendarContract.Attendees.ATTENDEE_EMAIL),
            "${CalendarContract.Attendees.EVENT_ID} = ?", arrayOf(event.eventId.toString()),
        ) { c -> c.getString(0)?.trim()?.ifEmpty { null } ?: c.getString(1)?.trim()?.ifEmpty { null } }
        return EventDetails(notes, people.distinct(), repeats(rule))
    }

    /** Where Android announces that a calendar changed. */
    val changes: Uri get() = CalendarContract.CONTENT_URI

    /** Calls [onChange] on the main thread whenever a calendar app or a sync changes something. */
    fun observe(onChange: () -> Unit): () -> Unit {
        if (!granted) return {}
        val observer = object : ContentObserver(Handler(Looper.getMainLooper())) {
            override fun onChange(selfChange: Boolean) = onChange()
        }
        resolver.registerContentObserver(changes, true, observer)
        return { resolver.unregisterContentObserver(observer) }
    }

    /** Shows the event in the phone's own calendar app. */
    fun openIntent(event: CalEvent): Intent =
        Intent(Intent.ACTION_VIEW, ContentUris.withAppendedId(CalendarContract.Events.CONTENT_URI, event.eventId))
            .putExtra(CalendarContract.EXTRA_EVENT_BEGIN_TIME, event.start)
            .putExtra(CalendarContract.EXTRA_EVENT_END_TIME, event.end)
            .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)

    private fun <T : Any> read(
        uri: Uri, columns: Array<String>, where: String? = null, args: Array<String>? = null, row: (Cursor) -> T?,
    ): List<T> = resolver.query(uri, columns, where, args, null)?.use { c ->
        buildList { while (c.moveToNext()) row(c)?.let(::add) }
    }.orEmpty()

    private fun opaque(color: Int): Int = color or 0xFF000000.toInt()

    private fun repeats(rule: String?): String? = when (rule?.let { Regex("FREQ=([A-Z]+)").find(it)?.groupValues?.get(1) }) {
        "DAILY" -> "Daily"
        "WEEKLY" -> "Weekly"
        "MONTHLY" -> "Monthly"
        "YEARLY" -> "Yearly"
        else -> null
    }

    private companion object {
        const val DAY_MS = 86_400_000L
    }
}
