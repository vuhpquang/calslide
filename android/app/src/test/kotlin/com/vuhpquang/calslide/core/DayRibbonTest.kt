package com.vuhpquang.calslide.core

import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Test
import java.time.LocalDate
import java.time.LocalDateTime
import java.time.ZoneId

class DayRibbonTest {
    private val hcm = DayIndexer(ZoneId.of("Asia/Ho_Chi_Minh"))
    private val berlin = DayIndexer(ZoneId.of("Europe/Berlin"))
    private val date = LocalDate.of(2026, 12, 9)
    private val day = hcm.index(date)

    private fun at(h: Int, m: Int = 0, on: LocalDate = date, ix: DayIndexer = hcm) =
        on.atTime(h, m).atZone(ix.zone).toInstant().toEpochMilli()

    private fun ev(id: String, start: Long, end: Long) = CalEvent(id, 1, 1, id, start, end, false)

    private fun blocks(vararg events: CalEvent, day: Int = this.day, ix: DayIndexer = hcm) =
        DayRibbon.blocks(DaySummary.make(day, events.toList(), emptyList(), WorkingTime.STANDARD, true, ix), 0.01, ix)

    @Test fun blocksSitAtTheirClockTime() {
        val b = blocks(ev("a", at(6), at(12))).single()
        assertEquals(0.25, b.from, 1e-9)
        assertEquals(0.5, b.to, 1e-9)
        assertEquals(1, b.lanes)
    }

    @Test fun overlapsShareTheHeight() {
        val b = blocks(ev("a", at(13, 30), at(15, 30)), ev("b", at(14, 30), at(15, 30)), ev("c", at(16), at(17)))
        assertEquals(listOf(0, 1, 0), b.map { it.lane })
        assertEquals(listOf(2, 2, 1), b.map { it.lanes })
    }

    @Test fun aNightReachesTheEdgeOfTheDay() {
        val late = ev("late", at(22, 30), at(5, on = date.plusDays(1)))
        assertEquals(1.0, blocks(late).single().to, 1e-9)
        val next = blocks(late, day = day + 1).single()
        assertEquals(0.0, next.from, 1e-9)
        assertEquals(5 / 24.0, next.to, 1e-9)
    }

    /** The clocks change on 28 March 2027 in Berlin: 23 hours long, and noon is still in the middle. */
    @Test fun theClockCountsWhenItChanges() {
        val on = LocalDate.of(2027, 3, 28)
        val b = blocks(ev("noon", at(12, on = on, ix = berlin), at(18, on = on, ix = berlin)), day = berlin.index(on), ix = berlin).single()
        assertEquals(0.5, b.from, 1e-9)
        assertEquals(0.75, b.to, 1e-9)
    }

    @Test fun nothingBeforeOrAfterTheDay() {
        assertEquals(0.0, DayRibbon.fraction(day, at(23, on = date.minusDays(1)), hcm), 0.0)
        assertEquals(1.0, DayRibbon.fraction(day, at(1, on = date.plusDays(1)), hcm), 0.0)
        assertTrue(blocks().isEmpty())
    }
}
