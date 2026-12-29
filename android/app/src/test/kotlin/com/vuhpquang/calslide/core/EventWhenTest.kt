package com.vuhpquang.calslide.core

import org.junit.Assert.assertEquals
import org.junit.Test
import java.time.LocalDateTime
import java.time.ZoneId
import java.util.Locale

class EventWhenTest {
    private val zone = ZoneId.of("Asia/Ho_Chi_Minh")
    private val ix = DayIndexer(zone)
    private fun at(d: Int, h: Int = 0, m: Int = 0) = LocalDateTime.of(2026, 12, d, h, m).atZone(zone).toInstant().toEpochMilli()
    private fun text(s: Long, e: Long, allDay: Boolean = false) = EventWhen.describe(CalEvent("x", 1, 1, "x", s, e, allDay), ix, Locale.UK, true)

    @Test fun wording() {
        assertEquals("Tue, 29 Dec 2026\n09:30 – 10:00", text(at(29, 9, 30), at(29, 10)))
        assertEquals("Tue, 29 Dec 2026\n22:00 – 00:00", text(at(29, 22), at(30)))
        assertEquals("Tue, 29 Dec, 22:30 –\nWed, 30 Dec 2026, 05:30", text(at(29, 22, 30), at(30, 5, 30)))
        assertEquals("Fri, 25 Dec 2026\nAll day", text(at(25), at(26), allDay = true))
        assertEquals("Fri, 11 Dec – Sun, 13 Dec 2026\nAll day", text(at(11), at(14), allDay = true))
        assertEquals("Tue, 29 Dec 2026\n09:30", text(at(29, 9, 30), at(29, 9, 30)))
    }
}
