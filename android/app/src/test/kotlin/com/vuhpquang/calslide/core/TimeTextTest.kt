package com.vuhpquang.calslide.core

import org.junit.Assert.assertEquals
import org.junit.Test
import java.time.LocalDateTime
import java.time.ZoneId
import java.util.Locale

class TimeTextTest {
    private val zone = ZoneId.of("Asia/Ho_Chi_Minh")
    private fun at(h: Int, m: Int = 0, d: Int = 9) = LocalDateTime.of(2026, 12, d, h, m).atZone(zone).toInstant().toEpochMilli()
    private val twelve = TimeText(Locale.US, false, zone)
    private val full = TimeText(Locale.US, true, zone)

    @Test fun theHalfOfTheDayIsSaidOnce() {
        assertEquals("9:45 – 11:00 AM", twelve.range(at(9, 45), at(11)))
        assertEquals("11:30 AM – 1:30 PM", twelve.range(at(11, 30), at(13, 30)))
        assertEquals("09:45 – 11:00", full.range(at(9, 45), at(11)))
    }

    /** From noon to midnight both ends say so: "12:00 PM – 12:00 AM". */
    @Test fun midnightEndsTheDay() {
        assertEquals("10:30 PM – 12:00 AM", twelve.range(at(22, 30), at(0, d = 10)))
        assertEquals("22:30 – 00:00", full.range(at(22, 30), at(0, d = 10)))
        assertEquals("a whole day isn't a moment", "12:00 AM – 12:00 AM", twelve.range(at(0), at(0, d = 10)))
    }

    @Test fun aMomentHasOneTime() = assertEquals("9:45 AM", twelve.range(at(9, 45), at(9, 45)))

    @Test fun otherLanguagesKeepTheirOwnWords() {
        val vi = TimeText(Locale.forLanguageTag("vi"), false, zone)
        assertEquals(vi.time(at(11)), vi.range(at(9, 45), at(11)).substringAfter(" – "))
        assertEquals("9:45", vi.range(at(9, 45), at(11)).substringBefore(" – "))
    }
}
