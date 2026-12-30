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

/** The Mac's `TileLayoutTests`, without its Click mode. */
class TileLayoutTest {
    private val ix = DayIndexer(ZoneId.of("UTC"))
    private val dec10 = ix.index(LocalDate.of(2026, 12, 10))

    private fun grid(from: Int = 0) = MonthGrid(YearMonth.of(2026, 12), (0 until 5).map { r -> (0 until 7).map { from + r * 7 + it } }, from..from + 34)

    @Test fun december2026() {
        val g = MonthGrid.of(dec10, ix, DayOfWeek.MONDAY)
        assertEquals(YearMonth.of(2026, 12), g.month)
        assertEquals(5, g.weeks.size)
        assertTrue(g.weeks.all { it.size == 7 })
        assertEquals(LocalDate.of(2026, 11, 30), ix.date(g.weeks[0][0]))
        assertEquals(31, g.monthDays.count())
        val tiles = TileLayout.tiles(g, 700.0, 500.0, null, 0.0, 2.0)
        assertFalse(tiles[0].inMonth)
        assertTrue(tiles[1].inMonth)
        assertEquals(35, tiles.size)
    }

    /** February 2027 starts on a Monday and fits four weeks; May 2027 needs six from a Monday. */
    @Test fun fourToSixWeeks() {
        fun weeks(y: Int, m: Int) = MonthGrid.of(ix.index(LocalDate.of(y, m, 15)), ix, DayOfWeek.MONDAY).weeks.size
        assertEquals(4, weeks(2027, 2))
        assertEquals(6, weeks(2027, 5))
    }

    @Test fun theSlideGrowsTheRowAndTheColumn() {
        val t = TileLayout.tiles(grid(), 700.0, 500.0, TileFocus(3.5, 2.5), 1.0, 2.0)
        val f = t.first { it.row == 2 && it.col == 3 }
        assertTrue(t.filter { it.row == 2 }.all { it.width <= f.width + 1e-9 })
        assertTrue(t.filter { it.col == 3 }.all { it.height <= f.height + 1e-9 })
        assertTrue(f.width > 100)
        assertTrue(f.height > 100)
        assertEquals(700.0 * 500, t.sumOf { it.width * it.height }, 0.01)
        assertEquals(700.0, t.filter { it.row == 0 }.sumOf { it.width }, 0.01)
        assertEquals(500.0, t.filter { it.col == 0 }.sumOf { it.height }, 0.01)
        assertEquals(0.0, t.minOf { it.x }, 1e-6)
        assertEquals(0.0, t.minOf { it.y }, 1e-6)
        assertEquals(700.0, t.maxOf { it.right }, 1e-6)
        assertEquals(500.0, t.maxOf { it.bottom }, 1e-6)
    }

    /** The focus glides: on the line between two tiles it opens both equally, and the grid keeps its place. */
    @Test fun focusBetweenTilesUnderAStrip() {
        val t = TileLayout.tiles(grid(), 700.0, 500.0, TileFocus(3.0, 2.5), 1.0, 2.0, top = 24.0)
        val a = t.first { it.row == 2 && it.col == 2 }
        val b = t.first { it.row == 2 && it.col == 3 }
        assertEquals(a.width, b.width, 1e-9)
        assertTrue(a.width > 100)
        assertEquals(24.0, t.minOf { it.y }, 1e-9)
        assertEquals(524.0, t.maxOf { it.bottom }, 1e-9)
        assertEquals(700.0, t.maxOf { it.right }, 1e-9)
    }

    @Test fun nothingOpenIsAnEvenGrid() {
        for (t in TileLayout.tiles(grid(), 700.0, 500.0, TileFocus(3.5, 2.5), 0.0, 2.0)) {
            assertEquals(100.0, t.width, 1e-9)
            assertEquals(100.0, t.height, 1e-9)
        }
    }

    @Test fun positionOfADay() {
        val g = grid(from = 100)
        assertEquals(TilePosition(0, 0), g.position(100))
        assertEquals(TilePosition(2, 3), g.position(117))
        assertNull(g.position(99))
        assertNull(g.position(135))
    }

    @Test fun anyFirstDayOfTheWeek() {
        for ((first, day) in listOf(DayOfWeek.SUNDAY to 29, DayOfWeek.MONDAY to 30, DayOfWeek.SATURDAY to 28)) {
            val g = MonthGrid.of(dec10, ix, first)
            val corner = ix.date(g.weeks[0][0])
            assertEquals(LocalDate.of(2026, 11, day), corner)
            assertEquals(first, corner.dayOfWeek)
            val days = g.weeks.flatten()
            assertTrue(g.monthDays.first in days && g.monthDays.last in days)
        }
    }
}
