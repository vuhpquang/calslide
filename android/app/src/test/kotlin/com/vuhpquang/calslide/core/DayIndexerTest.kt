package com.vuhpquang.calslide.core

import org.junit.Assert.assertEquals
import org.junit.Test
import java.time.LocalDate
import java.time.ZoneId
import java.time.ZoneOffset

class DayIndexerTest {
    private fun ix(zone: String) = DayIndexer(ZoneId.of(zone))

    @Test fun roundTripsAcrossDst() {
        val ix = ix("Europe/Berlin")
        val d0 = ix.index(LocalDate.of(2026, 1, 1))
        for (d in d0 until d0 + 365) assertEquals(d, ix.index(ix.startOfDay(d)))
        val spring = ix.index(LocalDate.of(2026, 3, 29))
        val autumn = ix.index(LocalDate.of(2026, 10, 25))
        assertEquals(23 * 3_600_000L, ix.startOfDay(spring + 1) - ix.startOfDay(spring))
        assertEquals(25 * 3_600_000L, ix.startOfDay(autumn + 1) - ix.startOfDay(autumn))
    }

    @Test fun dayZeroIs2001() = assertEquals(LocalDate.of(2001, 1, 1), ix("Asia/Ho_Chi_Minh").date(0))

    @Test fun sameInstantFallsOnDifferentDays() {
        val instant = LocalDate.of(2026, 12, 9).atTime(20, 0).toInstant(ZoneOffset.UTC).toEpochMilli()
        val a = ix("Asia/Ho_Chi_Minh")
        val b = ix("America/Los_Angeles")
        assertEquals(LocalDate.of(2026, 12, 10), a.date(a.index(instant)))
        assertEquals(LocalDate.of(2026, 12, 9), b.date(b.index(instant)))
    }

    /** All-day events are stored as UTC midnights: the date must survive in every zone. */
    @Test fun allDayKeepsItsDatesInEveryZone() {
        val begin = LocalDate.of(2026, 12, 24).atStartOfDay(ZoneOffset.UTC).toInstant().toEpochMilli()
        val end = LocalDate.of(2026, 12, 27).atStartOfDay(ZoneOffset.UTC).toInstant().toEpochMilli()
        for (zone in listOf("Asia/Ho_Chi_Minh", "America/Los_Angeles", "Pacific/Auckland", "UTC", "Pacific/Kiritimati")) {
            val ix = ix(zone)
            val (s, e) = AllDay.localRange(begin, end, ix)
            assertEquals(zone, LocalDate.of(2026, 12, 24), ix.date(ix.index(s)))
            assertEquals(zone, LocalDate.of(2026, 12, 26), ix.date(ix.index(e - 1)))
        }
    }

    @Test fun aBrokenAllDayEventStillLastsADay() {
        val begin = LocalDate.of(2026, 12, 24).atStartOfDay(ZoneOffset.UTC).toInstant().toEpochMilli()
        val ix = ix("Asia/Ho_Chi_Minh")
        val (s, e) = AllDay.localRange(begin, begin, ix)
        assertEquals(24 * 3_600_000L, e - s)
    }
}
