package com.vuhpquang.calslide.core

import java.time.DayOfWeek
import java.time.YearMonth
import java.time.format.DateTimeFormatter
import java.util.Locale

data class TilePosition(val row: Int, val col: Int)

/** A month as whole weeks: 4 to 6 rows of 7 day indices. [monthDays] are the ones that belong to [month]. */
data class MonthGrid(val month: YearMonth, val weeks: List<List<Int>>, val monthDays: IntRange) {
    /** Where [day] sits, null when the grid doesn't show it. */
    fun position(day: Int): TilePosition? {
        val row = weeks.indexOfFirst { day in it }
        return if (row < 0) null else TilePosition(row, weeks[row].indexOf(day))
    }

    /** "December 2026", or "Dec 2026" where that is too long. */
    fun title(locale: Locale, short: Boolean = false): String =
        DateTimeFormatter.ofPattern(if (short) "LLL yyyy" else "LLLL yyyy", locale).format(month).replaceFirstChar { it.titlecase(locale) }

    companion object {
        /** The month [day] is in, its weeks starting on [firstDay]. */
        fun of(day: Int, indexer: DayIndexer, firstDay: DayOfWeek): MonthGrid {
            val month = YearMonth.from(indexer.date(day))
            val first = indexer.index(month.atDay(1))
            val count = month.lengthOfMonth()
            val offset = (month.atDay(1).dayOfWeek.value - firstDay.value + 7) % 7
            val rows = (offset + count + 6) / 7
            return MonthGrid(month, List(rows) { r -> List(7) { first - offset + r * 7 + it } }, first until first + count)
        }
    }
}

data class Tile(val day: Int, val row: Int, val col: Int, val x: Double, val y: Double, val width: Double, val height: Double, val inMonth: Boolean) {
    val right: Double get() = x + width
    val bottom: Double get() = y + height
}

/** What is open, in tiles: `col + 0.5` / `row + 0.5` is a tile's centre, so the slide can glide between tiles. */
data class TileFocus(val x: Double, val y: Double)

object TileLayout {
    /**
     * The grid in [width] × [height] under [top]. The focused row and column want [openScale] times their even
     * size, with the weighting and the limits the timeline's days have.
     */
    fun tiles(grid: MonthGrid, width: Double, height: Double, focus: TileFocus?, progress: Double, openScale: Double, top: Double = 0.0): List<Tile> {
        fun axis(count: Int, total: Double, at: Double?): List<Column> = ColumnLayout.columns(
            TimeSpan(0.0, count.toDouble()), total, at, progress,
            SlideStyle(SlideStyle.WIDE_SIGMA, openScale * total / count, SlideStyle.MAX_OPEN_SHARE),
        )
        val xs = axis(7, width, focus?.x)
        val ys = axis(grid.weeks.size, height, focus?.y)
        return grid.weeks.flatMapIndexed { r, week ->
            week.mapIndexed { c, day -> Tile(day, r, c, xs[c].x, top + ys[r].x, xs[c].width, ys[r].width, day in grid.monthDays) }
        }
    }
}
