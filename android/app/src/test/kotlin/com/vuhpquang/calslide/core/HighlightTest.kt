package com.vuhpquang.calslide.core

import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test
import java.time.LocalDate
import java.time.ZoneId
import java.util.UUID

/** The Mac's `HighlightTests`. Its `CalendarDate` is a `LocalDate` here. */
class HighlightTest {
    private fun ix(zone: String = "Asia/Ho_Chi_Minh") = DayIndexer(ZoneId.of(zone))
    private fun cd(s: String): LocalDate = LocalDate.parse(s)
    private fun hl(label: String, start: String, end: String, color: HighlightColor = HighlightColor.Red) =
        Highlight(UUID.randomUUID(), label, color, cd(start), cd(end))
    private fun stored(start: String, end: String = "2026-12-31") =
        Highlights.decode("""[{"id":"${UUID.randomUUID()}","label":"x","color":"red","start":"$start","end":"$end"}]""")

    // MARK: the stored format, shared with the Mac

    @Test fun roundTrips() {
        val h = Highlight(UUID.randomUUID(), "Trip \"south\" & back", HighlightColor.Teal, cd("2026-12-24"), cd("2026-12-28"))
        assertEquals(listOf(h), Highlights.decode(Highlights.encode(listOf(h))))
        assertEquals("[]", Highlights.encode(emptyList()))
    }

    /** Written by the Mac's `Highlights.encode`: any key order, its ids in capitals. */
    @Test fun readsWhatTheMacWrites() {
        val mac = """[{"end":"2026-12-28","id":"3F2504E0-4F89-41D3-9A0C-0305E82C3301","color":"teal","label":"Trip","start":"2026-12-24"}]"""
        val h = Highlight(UUID.fromString("3f2504e0-4f89-41d3-9a0c-0305e82c3301"), "Trip", HighlightColor.Teal, cd("2026-12-24"), cd("2026-12-28"))
        assertEquals(listOf(h), Highlights.decode(mac))
    }

    @Test fun writesWhatTheMacReads() {
        val h = Highlight(UUID.fromString("3f2504e0-4f89-41d3-9a0c-0305e82c3301"), "Trip", HighlightColor.Gray, cd("2026-12-24"), cd("2026-12-28"))
        assertEquals(
            """[{"id":"3F2504E0-4F89-41D3-9A0C-0305E82C3301","label":"Trip","color":"gray","start":"2026-12-24","end":"2026-12-28"}]""",
            Highlights.encode(listOf(h)),
        )
    }

    @Test fun colourIdsAreAFileFormat() = assertEquals(
        listOf("red", "orange", "yellow", "green", "teal", "blue", "purple", "pink", "gray"), HighlightColor.entries.map { it.id },
    )

    @Test fun anUnknownColourIsGray() {
        val h = Highlights.decode("""[{"id":"${UUID.randomUUID()}","label":"x","color":"chartreuse","start":"2026-12-01","end":"2026-12-02"}]""")
        assertEquals(HighlightColor.Gray, h.single().color)
    }

    @Test fun missingFieldsAndNewerOnes() {
        val h = Highlights.decode("""[{"start":"2026-12-01","end":"2026-12-02","future":{"a":[1]}}]""").single()
        assertEquals("", h.label)
        assertEquals(HighlightColor.Gray, h.color)
    }

    @Test fun badEntriesAreSkipped() {
        val good = """{"id":"${UUID.randomUUID()}","label":"ok","color":"red","start":"2026-12-01","end":"2026-12-02"}"""
        assertEquals(listOf("ok"), Highlights.decode("""[$good,{"id":"zzz","start":"bad"},7,null]""").map { it.label })
        assertEquals("an id that isn't one", emptyList<Highlight>(), Highlights.decode(good.replace(Regex("\"id\":\"[^\"]+\""), "\"id\":\"zzz\"").let { "[$it]" }))
        for (junk in listOf("not json", "", "{}", "7", "[")) assertTrue(junk, Highlights.decode(junk).isEmpty())
    }

    @Test fun onlyRealFourDigitDates() {
        assertEquals(1, stored("2026-12-09").size)
        for (bad in listOf("2026-13-01", "2026-02-30", "nonsense", "2026-1-5", "12345-01-01", "+12345-01-01", "0000-01-01", "2026-12-09T00:00"))
            assertTrue(bad, stored(bad).isEmpty())
    }

    @Test fun decodingTidiesUp() {
        val list = Highlights.decode(
            """[{"id":"${UUID.randomUUID()}","label":" a ","color":"red","start":"2026-12-10","end":"2026-12-01"},
                {"id":"${UUID.randomUUID()}","label":"long","color":"red","start":"2020-01-01","end":"2026-01-01"}]""",
        )
        assertEquals("a", list[0].label)
        assertEquals(cd("2026-12-01"), list[0].start)
        assertEquals(366, list[1].dayCount)
    }

    // MARK: sanitizing

    @Test fun aReversedRangeIsSwapped() {
        val h = hl("a", "2026-12-10", "2026-12-01").sanitized()
        assertEquals(cd("2026-12-01"), h.start)
        assertEquals(cd("2026-12-10"), h.end)
    }

    @Test fun atMost366Days() {
        val h = hl("a", "2026-01-01", "2028-01-01").sanitized()
        assertEquals(cd("2026-01-01"), h.start)
        assertEquals(cd("2026-01-01").plusDays(365), h.end)
        assertEquals(366, h.dayCount)
        assertEquals(cd("2027-01-01"), hl("a", "2026-01-01", "2027-01-01").sanitized().end)
    }

    @Test fun theLabelIsTrimmed() = assertEquals("Trip", hl("  Trip \n", "2026-12-01", "2026-12-01").sanitized().label)

    // MARK: days

    @Test fun covering() {
        val ix = ix()
        val list = listOf(hl("a", "2026-12-01", "2026-12-05"), hl("b", "2026-12-05", "2026-12-05"), hl("c", "2026-12-06", "2026-12-07"))
        fun on(s: String) = Highlights.covering(ix.index(cd(s)), list, ix).map { it.label }
        assertEquals(listOf("a", "b"), on("2026-12-05"))
        assertEquals(listOf("a"), on("2026-12-01"))
        assertEquals(emptyList<String>(), on("2026-11-30"))
        assertEquals(listOf("c"), on("2026-12-07"))
    }

    /** Santiago springs forward at midnight, London falls back: the dates stay the dates. */
    @Test fun keepsItsDatesInEveryZone() {
        for ((zone, from) in listOf("America/Santiago" to "2026-09-05", "Europe/London" to "2026-10-24", "Pacific/Auckland" to "2026-09-26", "Asia/Ho_Chi_Minh" to "2026-12-01")) {
            val ix = ix(zone)
            val h = Highlight(UUID.randomUUID(), "a", HighlightColor.Red, cd(from), cd(from).plusDays(2))
            val days = h.dayRange(ix)
            assertEquals(zone, 3, days.count())
            assertEquals(zone, listOf(0L, 1, 2).map { cd(from).plusDays(it) }, days.map { ix.date(ix.index(ix.startOfDay(it))) })
        }
    }

    @Test fun theLastOneMadeGivesTheTint() {
        val ix = ix("Europe/London")
        val a = hl("a", "2026-10-24", "2026-10-26")
        val b = hl("b", "2026-10-26", "2026-10-27", HighlightColor.Blue)
        val days = a.dayRange(ix)
        val index = HighlightIndex(listOf(a, b), ix)
        assertEquals(listOf("a", "b"), index.on(days.last).map { it.label })
        assertEquals(HighlightColor.Blue, index.tint(days.last))
        assertEquals(HighlightColor.Red, index.tint(days.first))
        assertNull(index.tint(days.first - 1))
        assertTrue(index.on(days.first - 1).isEmpty())
    }

    // MARK: label pills

    @Test fun pillsPackOverlapsAndSkipUnlabelled() {
        val ix = ix()
        fun day(s: String) = ix.index(cd(s))
        val list = listOf(
            hl("a", "2026-12-01", "2026-12-05"), hl("b", "2026-12-04", "2026-12-06"), hl("c", "2026-12-06", "2026-12-08"),
            hl("", "2026-12-01", "2026-12-02"), hl("far", "2027-03-01", "2027-03-02"),
        )
        val visible = day("2026-12-03")..day("2026-12-31")
        val bars = Highlights.bars(list, visible, ix)
        assertEquals(listOf("a", "b", "c"), bars.map { it.highlight.label })
        assertEquals("c starts after a ends", listOf(0, 1, 0), bars.map { it.row })
        assertEquals("cut to the days in view", visible.first, bars[0].firstDay)
        assertEquals(day("2026-12-05"), bars[0].lastDay)
    }

    @Test fun pillsThatShareADayDoNotShareARow() {
        val ix = ix()
        val list = listOf(hl("a", "2026-12-01", "2026-12-05"), hl("b", "2026-12-05", "2026-12-06"))
        val visible = ix.index(cd("2026-12-01"))..ix.index(cd("2026-12-31"))
        assertEquals(listOf(0, 1), Highlights.bars(list, visible, ix).map { it.row })
    }

    @Test fun ofTwoStartingTogetherTheLongerComesFirst() {
        val ix = ix()
        val list = listOf(hl("short", "2026-12-01", "2026-12-01"), hl("long", "2026-12-01", "2026-12-05"))
        val visible = ix.index(cd("2026-12-01"))..ix.index(cd("2026-12-31"))
        assertEquals(listOf("long", "short"), Highlights.bars(list, visible, ix).map { it.highlight.label })
    }
}
