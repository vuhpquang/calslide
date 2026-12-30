package com.vuhpquang.calslide.core

import java.time.Instant
import java.time.LocalDate
import java.time.ZoneId
import java.time.ZoneOffset
import java.time.temporal.ChronoUnit

/** Maps instants and dates to integer day indices in [zone]. Day 0 is 2001-01-01. */
class DayIndexer(val zone: ZoneId) {
    /** Day starts never change for a zone, and layout asks for the same few hundred on every refresh. */
    private val starts = java.util.concurrent.ConcurrentHashMap<Int, Long>()

    fun index(date: LocalDate): Int = ChronoUnit.DAYS.between(EPOCH, date).toInt()

    fun index(millis: Long): Int = index(Instant.ofEpochMilli(millis).atZone(zone).toLocalDate())

    fun date(day: Int): LocalDate = EPOCH.plusDays(day.toLong())

    /** First instant of the day (not always midnight: some zones skip it on a DST change). */
    fun startOfDay(day: Int): Long =
        starts.getOrPut(day) { date(day).atStartOfDay(zone).toInstant().toEpochMilli() }

    /** The instant [hour] o'clock shows on `day`; 24 is the end of the day. */
    fun atHour(day: Int, hour: Int): Long = atMinute(day, hour * 60)

    /** The same for [minute]s after midnight; 1440 is the end of the day. */
    fun atMinute(day: Int, minute: Int): Long = when {
        minute <= 0 -> startOfDay(day)
        minute >= 1440 -> startOfDay(day + 1)
        else -> date(day).atTime(minute / 60, minute % 60).atZone(zone).toInstant().toEpochMilli()
    }

    companion object {
        val EPOCH: LocalDate = LocalDate.of(2001, 1, 1)
    }
}

object AllDay {
    /**
     * Android stores all-day events as UTC midnights. Read as instants they fall on the previous day west of
     * Greenwich and start at 07:00 in Vietnam; the *dates* are what counts, so take them in UTC and place them at
     * local midnights.
     */
    fun localRange(beginUtc: Long, endUtc: Long, indexer: DayIndexer): Pair<Long, Long> {
        val first = Instant.ofEpochMilli(beginUtc).atZone(ZoneOffset.UTC).toLocalDate()
        val last = Instant.ofEpochMilli(endUtc).atZone(ZoneOffset.UTC).toLocalDate()
        val a = indexer.index(first)
        val b = maxOf(indexer.index(last), a + 1)
        return indexer.startOfDay(a) to indexer.startOfDay(b)
    }
}
