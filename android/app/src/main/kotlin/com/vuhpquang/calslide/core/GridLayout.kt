package com.vuhpquang.calslide.core

import kotlin.math.abs
import kotlin.math.floor
import kotlin.math.max
import kotlin.math.roundToInt

/** A week of the month grid; on a phone the open day's [frame] hangs under it. */
data class WeekRow(val y: Double, val height: Double, val frame: Double = 0.0) {
    val bottom: Double get() = y + height
    val end: Double get() = bottom + frame
}

/** The month grid as it stands in one frame of the motion, in dp. */
class GridLayout(val grid: MonthGrid, val columns: List<Column>, val rows: List<WeekRow>) {
    /** The day whose cell is at the point; null over a frame, the weekday names and the space under the last week. */
    fun dayAt(x: Double, y: Double): Int? {
        val row = rows.indexOfFirst { y >= it.y && y < it.bottom }
        val col = columns.indexOfFirst { x >= it.x && x < it.right }
        return if (row < 0 || col < 0) null else grid.weeks[row][col]
    }

    fun inFrame(y: Double): Boolean = rows.any { y >= it.bottom && y < it.end }

    companion object {
        /** The frame takes this much of the grid at most, and never less than [FRAME_MIN]. */
        private const val FRAME_MAX = 0.564
        private const val FRAME_MIN = 0.42
        /** A closed week's date and two rows of marks, at the normal text size. */
        private const val WEEK_MIN = 44.0
        private const val OPEN_TILE = 262.0
        /** Weeks fall off faster than days: only the open one grows. */
        private const val WEEK_SIGMA = 0.42

        /** The phone's grid: even columns and weeks, and a frame as wide as the screen under the open day's week. */
        fun weeks(grid: MonthGrid, width: Double, height: Double, top: Double, focus: TileFocus, progress: Double, textScale: Double): GridLayout {
            val count = grid.weeks.size
            val frame = (height - count * WEEK_MIN * textScale).coerceIn(height * FRAME_MIN, height * FRAME_MAX) * progress
            val week = (height - frame) / count
            var y = top
            val rows = List(count) { r ->
                val share = max(0.0, 1 - abs(r + 0.5 - focus.y))
                WeekRow(y, week, frame * share).also { y = it.end }
            }
            return GridLayout(grid, List(7) { Column(it, it * width / 7, width / 7) }, rows)
        }

        /** The tablet's grid: the Mac's tiles, the open one as wide as the timeline's open day. */
        fun tiles(grid: MonthGrid, width: Double, height: Double, top: Double, focus: TileFocus, progress: Double, textScale: Double): GridLayout {
            val columns = ColumnLayout.columns(TimeSpan(0.0, 7.0), width, focus.x, progress, SlideStyle.forWidth(width, wide = true))
            val style = SlideStyle(WEEK_SIGMA, OPEN_TILE * textScale, SlideStyle.MAX_OPEN_SHARE)
            val rows = ColumnLayout.columns(TimeSpan(0.0, grid.weeks.size.toDouble()), height, focus.y, progress, style)
            return GridLayout(grid, columns, rows.map { WeekRow(top + it.x, it.width) })
        }
    }
}

/**
 * A finger sliding over the month grid, like [SlideTouch] over the timeline: it goes on from [from], the open day,
 * wherever the finger landed. Sideways one day per [column] dp, up and down one week per [WEEK].
 */
class GridSlide(private val x: Double, private val y: Double, private val from: Int, private val column: Double, private val sidewaysOnly: Boolean = false) {
    /** The day the slide has reached. */
    var day = from
        private set
    /** How far through [day] it is, 0…1. */
    var dayPart = 0.5
        private set
    /** How far towards the next week (or, below 0, the one before), −0.5…0.5. */
    var weekPart = 0.0
        private set

    fun move(toX: Double, toY: Double) {
        val at = from + 0.5 + (toX - x) / column
        val weeks = if (sidewaysOnly) 0.0 else (toY - y) / WEEK
        day = floor(at).toInt() + 7 * weeks.roundToInt()
        dayPart = at - floor(at)
        weekPart = weeks - weeks.roundToInt()
    }

    companion object {
        const val WEEK = 84.0
    }
}
