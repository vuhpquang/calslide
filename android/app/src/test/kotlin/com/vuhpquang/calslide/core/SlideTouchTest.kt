package com.vuhpquang.calslide.core

import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Test
import kotlin.math.abs

class SlideTouchTest {
    private val width = 412.0
    private val span = TimeSpan(1000.0, 14.0)
    private val style = SlideStyle.forWidth(width)

    private fun columns(open: Int) = ColumnLayout.columns(span, width, open + 0.5, 1.0, style)

    /** Touching any day starts on that day, whatever is open. */
    @Test fun startsOnTheDayDrawnUnderTheFinger() {
        for (open in 1000..1013) for (x in 4..408 step 12) {
            val cols = columns(open)
            val touch = SlideTouch(x.toDouble(), SlideTouch.drawn(x.toDouble(), cols)!!)
            assertEquals(ColumnLayout.columnAt(cols, x.toDouble())!!.day, touch.focus(x.toDouble(), span, width).toInt())
        }
    }

    /** One dp of finger never skips days: the focus moves smoothly while it blends to the absolute mapping. */
    @Test fun neverLeaps() {
        for (open in 1000..1013) for (from in listOf(40, 206, 370)) for (dir in listOf(-1, 1)) {
            val touch = SlideTouch(from.toDouble(), SlideTouch.drawn(from.toDouble(), columns(open))!!)
            var last = touch.focus(from.toDouble(), span, width)
            var x = from
            while (x + dir in 0..412) {
                x += dir
                val f = touch.focus(x.toDouble(), span, width)
                assertTrue("open $open from $from at $x: $last -> $f", abs(f - last) < 0.2)
                last = f
            }
        }
    }

    @Test fun bothEndsAreReachable() {
        val touch = SlideTouch(206.0, 1007.0)
        for (x in 206 downTo 0) touch.focus(x.toDouble(), span, width)
        assertEquals(1000, touch.focus(0.0, span, width).toInt())
        for (x in 0..412) touch.focus(x.toDouble(), span, width)
        assertEquals(1013, touch.focus(412.0, span, width).toInt())
    }

    @Test fun edgePanOnlyNearTheEdges() {
        assertEquals(0.0, SlideTouch.edgePan(206.0, width, 14.0), 0.0)
        assertTrue(SlideTouch.edgePan(2.0, width, 14.0) < 0)
        assertTrue(SlideTouch.edgePan(410.0, width, 14.0) > 0)
    }

    @Test fun springSettlesWithoutOvershoot() {
        val s = Spring(0.0).apply { target = 1.0 }
        var t = 0.0
        while (!s.settled && t < 1) {
            s.step(1.0 / 120)
            t += 1.0 / 120
            assertTrue(s.value <= 1.0 + 1e-9)
        }
        assertEquals(1.0, s.value, 0.0)
        assertTrue("settled after $t s", t < 0.45)
    }
}
