package com.vuhpquang.calslide.core

import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test

class SlideTouchTest {
    private val width = 412.0
    private val span = TimeSpan(1000.0, 14.0)
    private val perDay = width / span.dayCount

    /** Where the finger lands says nothing about the day: only how far it moves does. */
    @Test fun touchingAnywhereKeepsTheOpenDay() {
        for (open in 1000..1013) for (x in 0..412 step 4) {
            val touch = SlideTouch(x.toDouble(), open + 0.5)
            assertEquals(span, touch.move(x.toDouble(), span, width))
            assertEquals(open + 0.5, touch.focus, 0.0)
        }
    }

    /** The same distance is the same number of days, from anywhere on the screen and in both directions. */
    @Test fun everyDpCountsTheSame() {
        for (from in listOf(40.0, 206.0, 330.0)) for (days in listOf(-1, 1, 2)) {
            val touch = SlideTouch(from, 1007.5)
            touch.move(from + days * perDay, span, width)
            assertEquals(1007.5 + days, touch.focus, 1e-9)
        }
    }

    @Test fun slidingBackReturnsToTheSameDay() {
        val touch = SlideTouch(100.0, 1007.5)
        for (x in 100..180) touch.move(x.toDouble(), span, width)
        for (x in 180 downTo 100) touch.move(x.toDouble(), span, width)
        assertEquals(1007.5, touch.focus, 1e-9)
    }

    /** Past the first or last day the range comes along, so a slide never gets stuck there. */
    @Test fun theRangeFollowsPastItsEnds() {
        val later = SlideTouch(100.0, 1012.5)
        val after = later.move(100 + 4 * perDay, span, width)
        assertEquals(1016.5, later.focus, 1e-9)
        assertEquals(1016, after.visibleDays.last)
        assertEquals(span.dayCount, after.dayCount, 0.0)

        val earlier = SlideTouch(300.0, 1001.5)
        val before = earlier.move(300 - 4 * perDay, span, width)
        assertEquals(997.5, earlier.focus, 1e-9)
        assertEquals(997, before.visibleDays.first)
    }

    /** Lifted there, the range comes to rest on whole days with the open day in it. */
    @Test fun restsWithTheOpenDayInView() {
        for (tenth in 0..9) for (day in listOf(1000, 1001, 1013, 1014)) {
            val rest = TimeSpan(1000 + tenth / 10.0, 14.0).restingOn(day)
            assertEquals(rest.start, Math.rint(rest.start), 0.0)
            assertTrue("$day in ${rest.visibleDays}", day in rest.visibleDays)
        }
        assertEquals("nothing moves when it already rests", span, span.restingOn(1013))
    }

    /** A quick touch rolls a little under the fingertip: still a tap. A real slide isn't kept waiting. */
    @Test fun aQuickTouchMayRoll() {
        val slop = 8f
        assertFalse(SlideTouch.leavesTap(6f, slop, 500))
        assertFalse(SlideTouch.leavesTap(12f, slop, 60))
        assertTrue(SlideTouch.leavesTap(12f, slop, 200))
        assertTrue(SlideTouch.leavesTap(17f, slop, 20))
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
