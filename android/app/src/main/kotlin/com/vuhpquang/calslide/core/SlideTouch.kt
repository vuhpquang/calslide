package com.vuhpquang.calslide.core

import kotlin.math.abs

/**
 * Finger position → focus (fractional day). A mouse can use the absolute mapping (x across the width = days
 * across the span) because hovering starts at the edge; a finger lands anywhere, and the day drawn under it is
 * rarely the absolute one once a day is open. So a slide starts at the day *drawn* under the finger and blends
 * into the absolute mapping over the first [BLEND] dp travelled: no leap at touch-down, and both ends of the span
 * stay reachable.
 */
class SlideTouch(private val startX: Double, private val startFocus: Double) {
    private var travelled = 0.0
    private var lastX = startX

    fun focus(x: Double, span: TimeSpan, width: Double): Double {
        travelled += abs(x - lastX)
        lastX = x
        val startAbsolute = absolute(startX, span, width)
        val offset = startFocus - startAbsolute
        val blend = 1 - (travelled / BLEND).coerceIn(0.0, 1.0)
        return (absolute(x, span, width) + offset * blend)
            .coerceIn(span.start, span.end - 1e-6)
    }

    companion object {
        const val BLEND = 96.0

        fun absolute(x: Double, span: TimeSpan, width: Double): Double =
            span.start + (x / width).coerceIn(0.0, 1.0) * span.dayCount

        /** The fractional day drawn at [x]: the inverse of the laid-out columns. */
        fun drawn(x: Double, columns: List<Column>): Double? =
            ColumnLayout.columnAt(columns, x)?.let { it.day + ((x - it.x) / it.width).coerceIn(0.0, 0.999) }

        /** Days per second to pan while the finger rests within [zone] dp of an edge; 0 elsewhere. */
        fun edgePan(x: Double, width: Double, dayCount: Double, zone: Double = 28.0): Double {
            val depth = when {
                x < zone -> -(1 - x.coerceAtLeast(0.0) / zone)
                x > width - zone -> 1 - (width - x).coerceAtLeast(0.0) / zone
                else -> return 0.0
            }
            return depth * dayCount * 0.6
        }
    }
}
