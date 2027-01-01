package com.vuhpquang.calslide.core

import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Test
import java.time.LocalDate
import java.time.ZoneId
import java.util.Locale

class TimeSpanTest {
    private val ix = DayIndexer(ZoneId.of("Asia/Ho_Chi_Minh"))
    private fun day(y: Int, m: Int, d: Int) = ix.index(LocalDate.of(y, m, d)).toDouble()
    private fun title(start: Double, days: Double) = SpanTitle.make(TimeSpan(start, days), ix, Locale.US)

    @Test fun zoomKeepsAnchorDate() {
        val s = TimeSpan(100.0, 30.0)
        val z = s.zoomed(0.5, 0.25)
        assertEquals(15.0, z.dayCount, 1e-9)
        assertEquals(107.5, z.start + 0.25 * z.dayCount, 1e-9)
    }

    @Test fun zoomClamps() {
        val s = TimeSpan(100.0, 30.0)
        for (anchor in listOf(0.0, 0.25, 1.0)) {
            val a = s.start + anchor * s.dayCount
            for ((factor, days) in listOf(0.01 to 7.0, 100.0 to 366.0)) {
                val z = s.zoomed(factor, anchor)
                assertEquals(days, z.dayCount, 1e-9)
                assertEquals(a, z.start + anchor * z.dayCount, 1e-9)
            }
        }
    }

    @Test fun visibleDaysAndCentering() {
        assertEquals(10..17, TimeSpan(10.5, 7.0).visibleDays)
        assertEquals(10..16, TimeSpan(10.0, 7.0).visibleDays)
        val c = TimeSpan(0.0, 10.0).centered(50)
        assertEquals(50.5, c.start + c.dayCount / 2, 1e-9)
    }

    @Test fun monthContaining() =
        assertEquals(TimeSpan(day(2026, 12, 1), 31.0), TimeSpan.month(day(2026, 12, 17).toInt(), ix))

    @Test fun titles() {
        assertEquals("December 2026", title(day(2026, 12, 1), 31.0))
        assertEquals("2026", title(day(2026, 1, 1), 365.0))
        assertEquals("2026–2027", title(day(2026, 7, 1), 300.0))
        assertEquals("Nov – Dec 2026", title(day(2026, 11, 28), 7.0))
        assertEquals("Dec 2026 – Jan 2027", title(day(2026, 12, 28), 7.0))
        assertEquals("December 2026", title(day(2026, 12, 25), 7.2))
        assertEquals("December 2026", title(day(2026, 11, 20), 31.0))
    }

    @Test fun aShortTitleAtNewYearLeavesTheFirstYearOut() {
        val newYear = TimeSpan(day(2026, 12, 26), 14.0)
        assertEquals("Dec 2026 – Jan 2027", SpanTitle.make(newYear, ix, Locale.US))
        assertEquals("Dec – Jan 2027", SpanTitle.make(newYear, ix, Locale.US, short = true))
        assertEquals("Nov – Dec 2026", SpanTitle.make(TimeSpan(day(2026, 11, 24), 14.0), ix, Locale.US, short = true))
        assertEquals("January 2027", SpanTitle.make(TimeSpan(day(2027, 1, 1), 7.0), ix, Locale.US, short = true))
    }

    @Test fun theOpenDayNamesAMonthSizedSpan() {
        val span = TimeSpan(day(2026, 12, 27), 31.0)
        assertEquals("January 2027", SpanTitle.make(span, ix, Locale.US))
        assertEquals("December 2026", SpanTitle.make(span, ix, Locale.US, day(2026, 12, 29).toInt()))
    }

    @Test fun hourRanges() {
        assertEquals(HourRange(12, 16), HourRange(8, 12).withStart(12))
        assertEquals(HourRange(4, 8), HourRange(8, 12).withEnd(8))
        for (s in -1..25) for (e in -1..25) {
            val r = HourRange.sanitized(s, e)
            assertTrue("$s $e -> $r", r.start >= 0 && r.end <= 24 && r.end - r.start >= HourRange.MINIMUM)
        }
    }

    @Test fun offHours() {
        val w = WorkingTime.STANDARD
        assertEquals(listOf(0 until 540, 1080 until 1440), w.offHourRanges(HourRange.ALL))
        assertEquals(emptyList<IntRange>(), w.offHourRanges(HourRange(9, 18)))
        assertEquals(WorkingTime.STANDARD, WorkingTime.sanitized(w.days, 900, 600))
    }
}
