package com.vuhpquang.calslide.core

import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test
import java.time.LocalDate
import java.time.LocalDateTime
import java.time.ZoneId

class EventLayoutTest {
    private val zone = ZoneId.of("Europe/Berlin")
    private val ix = DayIndexer(zone)

    private fun at(m: Int, d: Int, h: Int = 0, mi: Int = 0) =
        LocalDateTime.of(2026, m, d, h, mi).atZone(zone).toInstant().toEpochMilli()

    private fun day(m: Int, d: Int) = ix.index(LocalDate.of(2026, m, d))

    private fun ev(id: String, s: Long, e: Long, allDay: Boolean = false) = CalEvent(id, 1, 1, id, s, e, allDay)

    @Test fun overnightEventInBothDays() {
        val d = day(5, 10)
        val by = EventLayout.bucket(listOf(ev("n", at(5, 10, 22), at(5, 11, 2))), d..d + 1, ix)
        val f0 = EventLayout.timedFrames(by[d]!!, HourRange.ALL, ix).single()
        val f1 = EventLayout.timedFrames(by[d + 1]!!, HourRange.ALL, ix).single()
        assertEquals(22.0 / 24, f0.top, 1e-9)
        assertEquals(1.0, f0.bottom, 1e-9)
        assertEquals(0.0, f1.top, 1e-9)
        assertEquals(2.0 / 24, f1.bottom, 1e-9)
    }

    @Test fun dstDayPositions() {
        val d = day(3, 29)
        val by = EventLayout.bucket(listOf(ev("d", at(3, 29, 3), at(3, 29, 4))), d..d, ix)
        val f = EventLayout.timedFrames(by[d]!!, HourRange.ALL, ix).single()
        assertEquals(2.0 / 23, f.top, 1e-9)
        assertEquals(3.0 / 23, f.bottom, 1e-9)
    }

    @Test fun eventEndingAtMidnightStaysInOneDay() {
        val d = day(5, 10)
        val by = EventLayout.bucket(listOf(ev("m", at(5, 10, 22), at(5, 11))), d..d + 1, ix)
        assertEquals(listOf("m"), by[d]?.timed?.map { it.id })
        assertNull(by[d + 1])
    }

    @Test fun zeroLengthEventOnItsStartDayOnly() {
        val d = day(5, 11)
        val by = EventLayout.bucket(listOf(ev("z", at(5, 11), at(5, 11))), d - 1..d + 1, ix)
        assertEquals(setOf(d), by.keys)
    }

    @Test fun multiDayEventIsClippedToTheRange() {
        val d = day(5, 10)
        val by = EventLayout.bucket(listOf(ev("trip", at(5, 1), at(6, 1), allDay = true)), d..d + 2, ix)
        assertEquals(setOf(d, d + 1, d + 2), by.keys)
    }

    @Test fun sortsUnsortedInput() {
        val de = DayEvents(1, emptyList(), listOf(ev("A", at(5, 10, 9), at(5, 10, 10)), ev("B", at(5, 10, 9), at(5, 10, 12))))
        assertEquals(listOf("B", "A"), de.timed.map { it.id })
    }

    @Test fun lanes() {
        val d = day(5, 10)
        val events = listOf(
            ev("C", at(5, 10, 11), at(5, 10, 12)), ev("B", at(5, 10, 10), at(5, 10, 12)), ev("A", at(5, 10, 9), at(5, 10, 11)),
        )
        val f = EventLayout.timedFrames(EventLayout.bucket(events, d..d, ix)[d]!!, HourRange.ALL, ix).associateBy { it.event.id }
        assertEquals(listOf(0, 1, 0), listOf("A", "B", "C").map { f[it]!!.lane })
        assertTrue(f.values.all { it.laneCount == 2 })
    }

    @Test fun overlapIgnoresTouching() {
        val a = ev("a", at(5, 10, 9), at(5, 10, 10))
        val b = ev("b", at(5, 10, 10), at(5, 10, 11))
        val c = ev("c", at(5, 10, 9), at(5, 10, 10, 30))
        assertEquals(emptySet<String>(), EventLayout.overlapping(listOf(a, b)))
        assertEquals(setOf("c", "b"), EventLayout.overlapping(listOf(c, b)))
    }

    @Test fun hourRangeClips() {
        val d = day(5, 10)
        val by = EventLayout.bucket(listOf(ev("a", at(5, 10, 6), at(5, 10, 9)), ev("b", at(5, 10, 21), at(5, 10, 22))), d..d, ix)
        val f = EventLayout.timedFrames(by[d]!!, HourRange(8, 20), ix).single()
        assertEquals("a", f.event.id)
        assertEquals(0.0, f.top, 1e-9)
        assertEquals(1.0 / 12, f.bottom, 1e-9)
    }

    @Test fun allDayRows() {
        val d = day(5, 10)
        val long = ev("long", at(5, 10), at(5, 13), true)
        val short = ev("short", at(5, 11), at(5, 12), true)
        val before = ev("before", at(5, 8), at(5, 11), true)
        assertEquals(
            listOf(AllDayBar(long, d, d + 2, 0), AllDayBar(short, d + 1, d + 1, 1)),
            EventLayout.allDayRows(listOf(long, short), d..d + 5, ix),
        )
        assertEquals(listOf(AllDayBar(before, d, d, 0)), EventLayout.allDayRows(listOf(before), d..d + 5, ix))
    }

    @Test fun shortTouchingEventsGetLanesWhenDrawnTaller() {
        val d = day(5, 10)
        val de = EventLayout.bucket(listOf(ev("a", at(5, 10, 9), at(5, 10, 9, 30)), ev("b", at(5, 10, 9, 30), at(5, 10, 9, 45))), d..d, ix)[d]!!
        assertEquals(listOf(0, 0), EventLayout.timedFrames(de, HourRange(6, 12), ix).map { it.lane })
        val tall = EventLayout.timedFrames(de, HourRange(6, 12), ix, 17.0 / 130)
        assertEquals(listOf(0, 1), tall.map { it.lane })
        assertEquals(0.5 / 6, tall[0].bottom - tall[0].top, 1e-9)
    }

    @Test fun busyHoursCountOverlapsOnceAndStopAtMidnight() {
        val d = day(5, 10)
        val events = listOf(ev("a", at(5, 10, 9), at(5, 10, 11)), ev("b", at(5, 10, 10), at(5, 10, 12)), ev("n", at(5, 10, 23), at(5, 11, 3)))
        val by = EventLayout.bucket(events, d..d + 1, ix)
        assertEquals(4f, EventLayout.busyHours(by[d]!!, ix), 1e-4f)
        assertEquals(3f, EventLayout.busyHours(by[d + 1]!!, ix), 1e-4f)
    }

    @Test fun detailThresholds() {
        assertEquals(
            listOf(DetailLevel.Full, DetailLevel.Title, DetailLevel.Tick, DetailLevel.Density),
            listOf(200.0, 80.0, 10.0, 3.0).map { DetailLevel.forColumnWidth(it) },
        )
    }
}
