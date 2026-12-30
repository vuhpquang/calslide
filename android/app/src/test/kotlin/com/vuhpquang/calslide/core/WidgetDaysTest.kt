package com.vuhpquang.calslide.core

import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Test

class WidgetDaysTest {
    private val today = 9494

    @Test fun startsWithTodayOpenInTheMiddle() {
        val w = WidgetDays.around(today)
        assertEquals(today, w.open)
        assertEquals(today - 2..today + 2, w.range)
    }

    @Test fun anotherDayOpensWhereItIs() {
        val w = WidgetDays.around(today).opening(today + 2, today)
        assertEquals(WidgetDays(today - 2, today + 2), w)
    }

    @Test fun aDayFromAnotherSizeOfTheWidgetIsFoundAroundToday() {
        // Turned to the size without arrows, which stays at today, while the big one is a month away.
        val w = WidgetDays.around(today + 30).opening(today + 1, today)
        assertEquals(WidgetDays(today - 2, today + 1), w)
    }

    @Test fun pagingMovesByWhatShowsAndKeepsTheOpenPlace() {
        assertEquals(WidgetDays(today + 3, today + 6), WidgetDays(today - 2, today + 1).paged(1))
        assertEquals(WidgetDays(today - 7, today - 4), WidgetDays(today - 2, today + 1).paged(-1))
    }

    @Test fun withoutArrowsTodayIsAlwaysInReach() {
        val near = WidgetDays(today - 2, today + 2)
        assertEquals(near, near.reaching(today))
        assertEquals(WidgetDays.around(today), WidgetDays.around(today + 5).reaching(today))
    }

    @Test fun whatWasOpenLastsUntilTheDayIsOver() {
        val w = WidgetDays(today - 2, today + 1)
        assertEquals(w, WidgetDays.restored(w.stored(today), today))
        assertEquals(WidgetDays.around(today + 1), WidgetDays.restored(w.stored(today), today + 1))
        for (bad in listOf(null, "", "x y z", "1 2", "$today 5 100")) assertEquals("$bad", WidgetDays.around(today), WidgetDays.restored(bad, today))
    }

    @Test fun theOpenDayTakesWhatTheOthersLeave() {
        assertEquals(listOf(40f, 40f, 200f, 40f, 40f), WidgetDays.around(today).widths(360f))
        val wide = WidgetDays(today, today).widths(900f)
        assertEquals(900f, wide.sum(), 0.01f)
        assertEquals(listOf(64f, 64f, 64f, 64f), wide.drop(1))
    }

    @Test fun sizesGoByTheRoom() {
        assertEquals(WidgetSize.Full, WidgetSize.of(380f, 388f))
        assertEquals(WidgetSize.Strip, WidgetSize.of(380f, 184f))
        assertEquals(WidgetSize.Day, WidgetSize.of(182f, 184f))
        assertEquals("tall and narrow", WidgetSize.Day, WidgetSize.of(182f, 388f))
    }

    @Test fun aDayThatFitsIsShownWhole() {
        assertEquals(0..4, WidgetList.shown(count = 5, finished = 3, room = 5, less = 4, others = false))
        assertTrue(WidgetList.shown(count = 0, finished = 0, room = 5, less = 4, others = false).isEmpty())
    }

    @Test fun aLongDayKeepsRoomForTheCount() {
        assertEquals(0..3, WidgetList.shown(count = 7, finished = 0, room = 5, less = 4, others = false))
        assertEquals("a hidden all-day event is counted too", 0..3, WidgetList.shown(count = 5, finished = 0, room = 5, less = 4, others = true))
    }

    @Test fun finishedEventsMakeRoomFirst() {
        assertEquals(2..5, WidgetList.shown(count = 7, finished = 2, room = 5, less = 4, others = false))
        assertEquals("no further than the end of the day", 3..6, WidgetList.shown(count = 7, finished = 6, room = 5, less = 4, others = false))
    }

    @Test fun noRoomAtAllShowsNothing() {
        assertTrue(WidgetList.shown(count = 3, finished = 1, room = 0, less = -1, others = false).isEmpty())
    }

    @Test fun redrawsWhenSomethingEndsOrTheDayDoes() {
        assertEquals(500L, WidgetList.nextChange(now = 400, ends = listOf(300, 900, 500), midnight = 1000))
        assertEquals(1000L, WidgetList.nextChange(now = 950, ends = listOf(300, 900), midnight = 1000))
        assertEquals("runs past midnight", 1000L, WidgetList.nextChange(now = 950, ends = listOf(1200), midnight = 1000))
    }
}
