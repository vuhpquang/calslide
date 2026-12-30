package com.vuhpquang.calslide.core

/**
 * A finger sliding over the days. What counts is how far it moves, never where it is: a slide starts from [focus],
 * the day that is already open, and every dp is worth the same part of a day, in both directions and anywhere on
 * the screen. Touching the screen changes nothing by itself; picking the day under a finger is what a tap is for.
 */
class SlideTouch(private var x: Double, focus: Double) {
    /** Where the slide has got to, in fractional days. */
    var focus = focus
        private set

    /** The finger is at [to] now. Returns [span], moved along when the slide goes past its first or last day. */
    fun move(to: Double, span: TimeSpan, width: Double): TimeSpan {
        focus += (to - x) / width * span.dayCount
        x = to
        return when {
            focus < span.start -> span.panned(focus - span.start)
            focus > span.end - INSIDE -> span.panned(focus - (span.end - INSIDE))
            else -> span
        }
    }

    /** The days moved under a finger that rests. */
    fun shift(days: Double) {
        focus += days
    }

    companion object {
        private const val INSIDE = 1e-6

        /** How long a touch may roll under the fingertip and still be a tap, and how far, in touch slops. */
        private const val ROLL_MS = 150L
        private const val ROLL_SLOPS = 2

        /** Has a finger that moved [distance], [elapsed] ms after it landed, stopped being a tap? */
        fun leavesTap(distance: Float, slop: Float, elapsed: Long): Boolean =
            distance > slop && (elapsed > ROLL_MS || distance > slop * ROLL_SLOPS)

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
