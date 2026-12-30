package com.vuhpquang.calslide.core

import kotlin.math.abs
import kotlin.math.ceil
import kotlin.math.exp
import kotlin.math.floor
import kotlin.math.max
import kotlin.math.min

/** One day column. A partly visible first / last day keeps its full [width] and extends past the edge. */
data class Column(val day: Int, val x: Double, val width: Double) {
    val right: Double get() = x + width
}

/**
 * The "open under the focus" weighting. [sigma] is the falloff in days and [openWidth] the wanted width of the
 * focused day. Narrow screens use a tighter falloff: with the Mac's 0.9 two wide neighbours eat the room and a
 * phone's open day would stop at about 164 dp.
 */
data class SlideStyle(val sigma: Double, val openWidth: Double, val maxOpenShare: Double) {
    companion object {
        const val COMPACT_BELOW = WindowLayout.MEDIUM_FROM
        /** The Mac's falloff and limit, for wide windows and the month grid. */
        const val WIDE_SIGMA = 0.9
        const val MAX_OPEN_SHARE = 0.6

        fun forWidth(width: Double, wide: Boolean = width >= COMPACT_BELOW): SlideStyle =
            if (wide) SlideStyle(WIDE_SIGMA, (width * 0.27).coerceIn(WIDE_OPEN_MIN, 300.0), MAX_OPEN_SHARE)
            else SlideStyle(0.55, width * 0.56, MAX_OPEN_SHARE)

        /** The Mac's open day, for where the calendars leave less: the other days keep a readable width. */
        private const val WIDE_OPEN_MIN = 250.0
    }
}

object ColumnLayout {
    private const val MAX_OPEN_OF_TOTAL_SPREAD = 0.9

    fun columns(span: TimeSpan, width: Double, focus: Double?, progress: Double, style: SlideStyle): List<Column> {
        val start = span.start
        val end = span.end
        val count = span.dayCount
        val first = floor(start).toInt()
        val last = max(first, ceil(end).toInt() - 1)

        fun vis(d: Int) = min(d + 1.0, end) - max(d.toDouble(), start)
        fun g(d: Int): Double {
            if (focus == null) return 0.0
            val dx = d + 0.5 - focus
            return exp(-(dx * dx) / (2 * style.sigma * style.sigma))
        }

        var gSum = 0.0
        for (d in first..last) gSum += g(d) * vis(d)
        val open = minOf(style.openWidth, width * style.maxOpenShare, MAX_OPEN_OF_TOTAL_SPREAD * width / max(gSum, 1.0))
        var amount = 0.0
        if (focus != null && gSum > 0 && open > width / count) {
            amount = (width - open * count) / (open * gSum - width)
            if (!(amount > 0)) amount = 0.0
        }
        val a = amount * progress.coerceIn(0.0, 1.0)
        val k = width / (count + a * gSum)

        var cursor = 0.0
        val out = ArrayList<Column>(last - first + 1)
        for (d in first..last) {
            val full = k * (1 + a * g(d))
            val visible = full * vis(d)
            out.add(Column(d, if (d == first) cursor - (full - visible) else cursor, full))
            cursor += visible
        }
        return out
    }

    fun columnAt(columns: List<Column>, x: Double): Column? {
        if (columns.isEmpty()) return null
        return columns.firstOrNull { x >= it.x && x < it.right }
            ?: columns.minByOrNull { min(abs(x - it.x), abs(x - it.right)) }
    }
}
