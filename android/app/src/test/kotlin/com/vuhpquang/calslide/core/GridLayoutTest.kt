package com.vuhpquang.calslide.core

import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test
import java.time.DayOfWeek
import java.time.LocalDate
import java.time.YearMonth
import java.time.ZoneId

class GridLayoutTest {
    private val ix = DayIndexer(ZoneId.of("Asia/Ho_Chi_Minh"))
    private fun day(s: String) = ix.index(LocalDate.parse(s))
    private val december = MonthGrid.of(day("2026-12-30"), ix, DayOfWeek.SUNDAY)
    private fun phone(open: String? = "2026-12-30", progress: Double = 1.0, height: Double = 706.0, scale: Double = 1.0) =
        GridLayout.weeks(december, 412.0, height, 24.0, at(december, day(open ?: "2026-12-30")), if (open == null) 0.0 else progress, scale)
    private fun at(grid: MonthGrid, day: Int) = grid.position(day)!!.let { TileFocus(it.col + 0.5, it.row + 0.5) }

    // MARK: the phone's open week

    @Test fun sevenEvenColumns() = phone().columns.forEachIndexed { i, c ->
        assertEquals(412.0 / 7, c.width, 1e-9)
        assertEquals(i * 412.0 / 7, c.x, 1e-9)
    }

    /** The board: 398 dp of a 706 dp grid. */
    @Test fun theFrameOpensUnderItsWeekAndTheWeeksStayEven() {
        val rows = phone().rows
        assertEquals(398.0, rows[4].frame, 1.0)
        assertEquals(listOf(0.0, 0.0, 0.0, 0.0), rows.take(4).map { it.frame })
        for (r in rows) assertEquals(rows[0].height, r.height, 1e-9)
        assertEquals(24.0 + 706.0, rows[4].y + rows[4].height + rows[4].frame, 1e-9)
    }

    @Test fun weeksBelowTheFrameMoveDown() {
        val rows = phone("2026-12-08").rows
        assertTrue(rows[1].frame > 390)
        assertEquals(rows[1].y + rows[1].height + rows[1].frame, rows[2].y, 1e-9)
    }

    @Test fun nothingOpenFillsTheHeightWithWeeks() {
        val rows = phone(open = null).rows
        assertEquals(706.0 / 5, rows[0].height, 1e-9)
        assertTrue(rows.all { it.frame == 0.0 })
    }

    /** Between two weeks the frame is shared, so the weeks around it never jump. */
    @Test fun aSlideBetweenWeeksSharesTheFrame() {
        val rows = GridLayout.weeks(december, 412.0, 706.0, 24.0, TileFocus(3.5, 2.75), 1.0, 1.0).rows
        assertEquals(398.0, rows[2].frame + rows[1].frame + rows[3].frame, 1.0)
        assertTrue(rows[2].frame > rows[3].frame && rows[3].frame > 0)
    }

    @Test fun aSmallScreenOrLargeTextKeepsBothReadable() {
        for (height in listOf(250.0, 440.0, 520.0, 706.0)) for (scale in listOf(1.0, 1.3, 2.0)) {
            val rows = phone(height = height, scale = scale).rows
            assertTrue("$height $scale", rows[4].frame >= height * 0.41 && rows[4].frame <= height * 0.57)
        }
    }

    // MARK: what a point is on

    @Test fun aPointIsADayTheFrameOrNothing() {
        val g = phone("2026-12-08")
        assertEquals(day("2026-12-08"), g.dayAt(412.0 / 7 * 2.5, g.rows[1].y + 5))
        assertEquals(day("2026-12-26"), g.dayAt(411.0, g.rows[3].y + 1))
        val inFrame = g.rows[1].y + g.rows[1].height + 100
        assertNull(g.dayAt(100.0, inFrame))
        assertTrue(g.inFrame(inFrame))
        assertFalse(g.inFrame(g.rows[1].y + 5))
        assertNull("the weekday names", g.dayAt(100.0, 10.0))
        assertNull("under the last week", g.dayAt(100.0, 740.0))
    }

    // MARK: the tablet's tiles

    @Test fun theTouchedTileOpensBothWays() {
        val g = GridLayout.tiles(december, 896.0, 566.0, 24.0, at(december, day("2026-12-30")), 1.0, 1.0)
        assertEquals("as wide as the timeline's open day", 250.0, g.columns[3].width, 4.0)
        assertEquals(262.0, g.rows[4].height, 2.0)
        assertTrue(g.columns[2].width > g.columns[0].width)
        assertEquals(896.0, g.columns.sumOf { it.width }, 1e-6)
        assertEquals(566.0, g.rows.sumOf { it.height }, 1e-6)
        assertTrue(g.rows.all { it.frame == 0.0 })
        assertEquals(day("2026-12-30"), g.dayAt(g.columns[3].x + 5, g.rows[4].y + 5))
    }

    @Test fun closedTilesAreEven() {
        val g = GridLayout.tiles(december, 896.0, 566.0, 24.0, at(december, day("2026-12-30")), 0.0, 1.0)
        assertEquals(128.0, g.columns[3].width, 1e-6)
        assertEquals(566.0 / 5, g.rows[4].height, 1e-6)
    }

    // MARK: the slide

    private fun slide(from: String, dx: Double = 0.0, dy: Double = 0.0): GridSlide = GridSlide(100.0, 100.0, day(from), 60.0).also { it.move(100.0 + dx, 100.0 + dy) }

    @Test fun landingOnTheScreenMovesNothing() {
        val s = slide("2026-12-30")
        assertEquals(day("2026-12-30"), s.day)
        assertEquals(0.5, s.dayPart, 1e-9)
        assertEquals(0.0, s.weekPart, 1e-9)
    }

    @Test fun sidewaysIsOneDayPerColumn() {
        assertEquals(day("2026-12-31"), slide("2026-12-30", dx = 60.0).day)
        assertEquals(day("2026-12-30"), slide("2026-12-30", dx = 29.0).day)
        assertEquals(day("2026-12-31"), slide("2026-12-30", dx = 31.0).day)
        assertEquals("past the week's end comes the next week", day("2027-01-03"), slide("2026-12-30", dx = 240.0).day)
        assertEquals(day("2026-12-25"), slide("2026-12-30", dx = -300.0).day)
    }

    @Test fun upAndDownIsOneWeekPer84() {
        assertEquals(day("2026-12-23"), slide("2026-12-30", dy = -84.0).day)
        assertEquals(day("2026-12-30"), slide("2026-12-30", dy = -41.0).day)
        assertEquals(day("2026-12-16"), slide("2026-12-30", dy = -168.0).day)
        val s = slide("2026-12-16", dy = 21.0)
        assertEquals(0.25, s.weekPart, 1e-9)
    }

    @Test fun insideTheFrameOnlySidewaysCounts() {
        val s = GridSlide(100.0, 100.0, day("2026-12-16"), 60.0, sidewaysOnly = true)
        s.move(160.0, 400.0)
        assertEquals(day("2026-12-17"), s.day)
        assertEquals(0.0, s.weekPart, 1e-9)
    }

    @Test fun theTitleIsTheMonth() {
        assertEquals(YearMonth.of(2026, 12), december.month)
        assertEquals("December 2026", december.title(java.util.Locale.UK))
        assertEquals("Tháng 12 2026", december.title(java.util.Locale.forLanguageTag("vi")))
    }
}
