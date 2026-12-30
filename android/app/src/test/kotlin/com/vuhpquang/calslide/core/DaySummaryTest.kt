package com.vuhpquang.calslide.core

import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test
import java.time.LocalDate
import java.time.LocalDateTime
import java.time.ZoneId

/** The Mac's `DaySummaryTests`, without ZenTask's tasks (the phone has no feed of them). */
class DaySummaryTest {
    private val hcm = DayIndexer(ZoneId.of("Asia/Ho_Chi_Minh"))
    private val santiago = DayIndexer(ZoneId.of("America/Santiago"))
    /** A Wednesday. */
    private val day = hcm.index(LocalDate.of(2026, 12, 9))

    private fun at(h: Int, m: Int = 0, d: Int = 9, month: Int = 12, ix: DayIndexer = hcm) =
        LocalDateTime.of(2026, month, d, h, m).atZone(ix.zone).toInstant().toEpochMilli()

    private fun ev(id: String, start: Long, end: Long, cal: Long = WORK, allDay: Boolean = false) = CalEvent(id, 1, cal, id, start, end, allDay)

    private val calendars = listOf(CalendarInfo(WORK, "Work", 0, "A"), CalendarInfo(HOME, "Home", 0, "A"), CalendarInfo(GYM, "Gym", 0, "A"))

    private fun make(vararg events: CalEvent, day: Int = this.day, work: WorkingTime = WorkingTime.STANDARD, isWorkDay: Boolean = true, ix: DayIndexer = hcm) =
        DaySummary.make(day, events.toList(), calendars, work, isWorkDay, ix)

    private fun free(from: Long, to: Long) = DaySummary.Free(from, to)
    private fun gaps(s: DaySummary) = s.schedule.filterIsInstance<DaySummary.Free>()
    private fun items(s: DaySummary) = s.schedule.filterIsInstance<DaySummary.Item>()

    @Test fun anEmptyWorkDayIsAllFree() {
        val s = make()
        assertEquals(0, s.busyMinutes)
        assertEquals(540, s.freeWorkMinutes)
        assertEquals(0, s.eventCount)
        assertTrue(s.schedule.isEmpty() && s.allDay.isEmpty() && s.byCalendar.isEmpty())
        assertTrue(s.isEmpty)
    }

    @Test fun overlapsAreBusyOnce() {
        val s = make(ev("a", at(10), at(11, 30)), ev("b", at(11), at(12)))
        assertEquals(120, s.busyMinutes)
        assertEquals(540 - 120, s.freeWorkMinutes)
        assertEquals(2, s.eventCount)
    }

    @Test fun anEventInsideAnotherCountsOnce() = assertEquals(180, make(ev("a", at(10), at(13)), ev("b", at(11), at(12))).busyMinutes)

    @Test fun aNightIsCutAtMidnight() {
        val e = ev("late", at(22, d = 8), at(1))
        val s = make(e)
        assertEquals(60, s.busyMinutes)
        assertEquals("outside working hours", 540, s.freeWorkMinutes)
        val item = items(s).single()
        assertEquals(hcm.startOfDay(day), item.start)
        assertEquals(at(1), item.end)
        assertTrue(item.continuesBefore)
        assertFalse(item.continuesAfter)
        val before = make(e, day = day - 1)
        assertEquals(120, before.busyMinutes)
        assertTrue(items(before).single().continuesAfter)
    }

    @Test fun endingAtMidnightIsNotOnTheNextDay() = assertEquals(0, make(ev("x", at(22, d = 8), hcm.startOfDay(day))).eventCount)

    @Test fun aZeroLengthEventIsListedButNotBusy() {
        val s = make(ev("z", at(10), at(10)))
        assertEquals(1, s.eventCount)
        assertEquals(0, s.busyMinutes)
        assertEquals(1, items(s).size)
        assertEquals(540, s.freeWorkMinutes)
    }

    @Test fun gapsAreInsideWorkingHoursAndHalfAnHourOrMore() {
        val s = make(ev("a", at(8), at(9, 30)), ev("b", at(10), at(11)), ev("c", at(11, 20), at(17, 20)))
        assertEquals(listOf(free(at(9, 30), at(10)), free(at(17, 20), at(18))), gaps(s))
        assertEquals("the 20 minutes count, though they have no row", 540 - 450, s.freeWorkMinutes)
    }

    @Test fun gapsSitBetweenTheEvents() {
        val s = make(ev("a", at(10), at(11)), ev("b", at(12), at(13)))
        assertEquals(listOf("free", "a", "free", "b", "free"), s.schedule.map { if (it is DaySummary.Item) it.event.id else "free" })
    }

    @Test fun overlappingEventsLeaveNoGap() {
        val s = make(ev("a", at(10), at(12)), ev("b", at(11), at(14)))
        assertEquals(listOf(free(at(9), at(10)), free(at(14), at(18))), gaps(s))
    }

    @Test fun aDayOffHasNoFreeTime() {
        val s = make(ev("a", at(10), at(11)), isWorkDay = false)
        assertNull(s.freeWorkMinutes)
        assertEquals(60, s.busyMinutes)
        assertEquals(1, s.schedule.size)
    }

    @Test fun allDayEventsAreNotBusy() {
        val s = make(ev("holiday", hcm.startOfDay(day), hcm.startOfDay(day + 1), allDay = true))
        assertEquals(1, s.allDay.size)
        assertEquals(0, s.busyMinutes)
        assertEquals(1, s.eventCount)
        assertEquals(540, s.freeWorkMinutes)
        assertTrue(s.schedule.isEmpty())
        assertFalse(s.isEmpty)
    }

    @Test fun anAllDayEventKnowsWhichOfItsDaysThisIs() {
        val trip = ev("trip", hcm.startOfDay(day - 2), hcm.startOfDay(day + 1), allDay = true)
        val item = make(trip).allDay.single()
        assertEquals(3, item.dayNumber)
        assertEquals(3, item.dayCount)
        assertTrue(item.isSpanning)
        assertEquals(1, make(trip, day = day - 2).allDay.single().dayNumber)
        assertFalse(make(ev("one", hcm.startOfDay(day), hcm.startOfDay(day + 1), allDay = true)).allDay.single().isSpanning)
    }

    @Test fun calendarsWithTheMostEventsFirst() {
        val s = make(
            ev("a", at(10), at(11), HOME), ev("b", at(12), at(13), WORK), ev("c", at(14), at(15), WORK), ev("d", at(16), at(17), GYM),
            ev("e", at(16), at(17), cal = 99),
        )
        assertEquals(listOf("Work" to 2, "Gym" to 1, "Home" to 1), s.byCalendar.map { it.calendar.title to it.count })
    }

    @Test fun otherDaysAreIgnored() = assertEquals(0, make(ev("other", at(10, d = 10), at(11, d = 10))).eventCount)

    /** Santiago springs forward at midnight on 2026-09-06: the day has 23 hours. */
    @Test fun aShortDayCountsRealMinutes() {
        val d = santiago.index(LocalDate.of(2026, 9, 6))
        assertEquals(23 * 3_600_000L, santiago.startOfDay(d + 1) - santiago.startOfDay(d))
        val s = make(ev("a", at(10, d = 6, month = 9, ix = santiago), at(11, d = 6, month = 9, ix = santiago)), day = d, ix = santiago)
        assertEquals(60, s.busyMinutes)
        assertEquals(480, s.freeWorkMinutes)
        val night = ev("c", at(22, d = 5, month = 9, ix = santiago), at(2, d = 6, month = 9, ix = santiago))
        assertEquals(60, make(night, day = d, ix = santiago).busyMinutes)
    }

    @Test fun workingAroundTheClockFollowsTheDaysLength() {
        val always = WorkingTime.STANDARD.copy(start = 0, end = 1440)
        val s = make(ev("a", at(10), at(11)), work = always)
        assertEquals(1440 - 60, s.freeWorkMinutes)
        assertEquals(listOf(free(at(0), at(10)), free(at(11), hcm.startOfDay(day + 1))), gaps(s))
        for ((month, d, hours) in listOf(Triple(9, 6, 23), Triple(4, 5, 24), Triple(4, 4, 25))) {
            val it = santiago.index(LocalDate.of(2026, month, d))
            assertEquals(hours * 3_600_000L, santiago.startOfDay(it + 1) - santiago.startOfDay(it))
            assertEquals(hours * 60, make(day = it, work = always, ix = santiago).freeWorkMinutes)
        }
    }

    @Test fun noGapsWhenWorkingHoursAreUntouched() {
        val s = make(ev("call", at(7), at(8)))
        assertTrue(gaps(s).isEmpty())
        assertEquals(540, s.freeWorkMinutes)
    }

    @Test fun thirtyMinutesShowAndTwentyNineDoNot() {
        fun gapAfterTen(next: Long) = gaps(make(ev("a", at(9), at(10)), ev("b", next, at(18))))
        assertEquals(listOf(free(at(10), at(10, 30))), gapAfterTen(at(10, 30)))
        assertTrue(gapAfterTen(at(10, 29)).isEmpty())
        assertTrue("29 min 31 s doesn't round up", gapAfterTen(at(10, 29) + 31_000).isEmpty())
    }

    @Test fun durations() {
        assertEquals("4 h 30 min", DurationText.of(270))
        assertEquals("3 h", DurationText.of(180))
        assertEquals("45 min", DurationText.of(45))
        assertEquals("0 min", DurationText.of(0))
    }

    private companion object {
        const val WORK = 1L
        const val HOME = 2L
        const val GYM = 3L
    }
}
