package com.vuhpquang.calslide

import android.Manifest
import android.content.Intent
import android.os.SystemClock
import android.view.InputDevice
import android.view.MotionEvent
import android.view.MotionEvent.PointerCoords
import android.view.MotionEvent.PointerProperties
import androidx.test.platform.app.InstrumentationRegistry
import com.vuhpquang.calslide.core.ColumnLayout
import org.junit.After
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertTrue
import org.junit.Before
import org.junit.Test

/** The fingers, for real: what `adb shell input` can't do (two of them) and what the slide must keep doing. */
class GestureTest {
    private val inst = InstrumentationRegistry.getInstrumentation()
    private val app get() = inst.targetContext.applicationContext as CalSlideApplication
    private val model get() = app.timeline
    private val width get() = inst.targetContext.resources.displayMetrics.widthPixels.toFloat()
    private var slots = false
    private var sidebar: Boolean? = null
    private val height get() = inst.targetContext.resources.displayMetrics.heightPixels.toFloat()

    @Before fun open() {
        inst.uiAutomation.grantRuntimePermission(inst.targetContext.packageName, Manifest.permission.READ_CALENDAR)
        val intent = Intent(inst.targetContext, MainActivity::class.java).addFlags(Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_CLEAR_TASK)
        slots = app.prefs.timeSlots
        sidebar = app.prefs.sidebar
        inst.startActivitySync(intent)
        // Without the hours' column and the calendars the middle of the screen is the middle of the range.
        onMain { app.prefs.timeSlots = false; app.prefs.sidebar = false }
        SystemClock.sleep(2500)
    }

    @After fun putBack() = onMain { app.prefs.timeSlots = slots; app.prefs.sidebar = sidebar }

    private fun <T> onMain(block: () -> T): T {
        var out: T? = null
        inst.runOnMainSync { out = block() }
        @Suppress("UNCHECKED_CAST") return out as T
    }

    /** Fingers go from [from] to [to] (x as shares of the width, at mid-height) in [steps]. */
    private fun drag(from: List<Float>, to: List<Float>, y: Float = 0.6f, steps: Int = 20) {
        val down = SystemClock.uptimeMillis()
        val n = from.size
        val props = Array(n) { i -> PointerProperties().apply { id = i; toolType = MotionEvent.TOOL_TYPE_FINGER } }
        fun send(action: Int, count: Int, f: Float) {
            val coords = Array(count) { i ->
                PointerCoords().apply { x = (from[i] + (to[i] - from[i]) * f) * width; this.y = y * height; pressure = 1f; size = 1f }
            }
            val e = MotionEvent.obtain(
                down, SystemClock.uptimeMillis(), action, count, props, coords, 0, 0, 1f, 1f, 0, 0, InputDevice.SOURCE_TOUCHSCREEN, 0,
            )
            assertTrue(inst.uiAutomation.injectInputEvent(e, true))
            e.recycle()
        }
        fun pointer(action: Int, i: Int) = action or (i shl MotionEvent.ACTION_POINTER_INDEX_SHIFT)
        send(MotionEvent.ACTION_DOWN, 1, 0f)
        for (i in 1 until n) send(pointer(MotionEvent.ACTION_POINTER_DOWN, i), i + 1, 0f)
        for (s in 1..steps) { send(MotionEvent.ACTION_MOVE, n, s.toFloat() / steps); SystemClock.sleep(12) }
        for (i in n - 1 downTo 1) send(pointer(MotionEvent.ACTION_POINTER_UP, i), i + 1, 1f)
        send(MotionEvent.ACTION_UP, 1, 1f)
        SystemClock.sleep(1500)
    }

    private fun show(days: Double) {
        onMain { model.close(); model.zoomBy(days / model.span.dayCount) }
        SystemClock.sleep(1500)
        assertEquals(days, onMain { model.span.dayCount }, 0.5)
    }

    @Test fun pinchingOutZoomsInAroundTheFingers() {
        show(60.0)
        val before = onMain { model.span }
        val middle = before.start + before.dayCount / 2
        drag(listOf(0.4f, 0.6f), listOf(0.2f, 0.8f))
        val after = onMain { model.span }
        assertEquals("three times the distance shows a third of the days", 20.0, after.dayCount, 3.0)
        assertEquals("the day between the fingers stays there", middle, after.start + after.dayCount / 2, 1.5)
    }

    @Test fun pinchingInZoomsOut() {
        show(30.0)
        drag(listOf(0.2f, 0.8f), listOf(0.4f, 0.6f))
        assertEquals(90.0, onMain { model.span.dayCount }, 14.0)
    }

    @Test fun twoFingersPanWithoutZooming() {
        show(30.0)
        val before = onMain { model.span }
        drag(listOf(0.6f, 0.8f), listOf(0.2f, 0.4f))
        val after = onMain { model.span }
        assertEquals(before.dayCount, after.dayCount, 1.5)
        assertEquals("the days follow the fingers", before.start + 12, after.start, 3.0)
    }

    @Test fun oneFingerSlidesDaysOpenAndLeavesTheLastOne() {
        show(30.0)
        val before = onMain { model.span }
        drag(listOf(0.3f), listOf(0.7f))
        assertNotNull(onMain { model.openDay })
        val after = onMain { model.span }
        assertEquals("a slide away from the edges doesn't move the range", before.start, after.start, 0.1)
        assertEquals(before.dayCount, after.dayCount, 0.1)
        val first = onMain { model.openDay!! }
        drag(listOf(0.7f), listOf(0.3f))
        assertTrue("sliding back opens an earlier day", onMain { model.openDay!! } < first)
    }

    /** One finger down at [x] (a share of the width) for [ms], rolling [roll] dp to the right meanwhile. */
    private fun touch(x: Float, ms: Long = 60, roll: Float = 0f) {
        val at = x * width
        val by = roll * inst.targetContext.resources.displayMetrics.density
        val down = SystemClock.uptimeMillis()
        fun send(action: Int, px: Float, time: Long) {
            // Without a tool type Android calls it unknown, and only a finger is a finger to the timeline.
            val props = arrayOf(PointerProperties().apply { id = 0; toolType = MotionEvent.TOOL_TYPE_FINGER })
            val coords = arrayOf(PointerCoords().apply { this.x = px; y = 0.6f * height; pressure = 1f; size = 1f })
            val e = MotionEvent.obtain(down, time, action, 1, props, coords, 0, 0, 1f, 1f, 0, 0, InputDevice.SOURCE_TOUCHSCREEN, 0)
            assertTrue(inst.uiAutomation.injectInputEvent(e, true))
            e.recycle()
        }
        // The events carry the times a finger would have; a loaded emulator delivers them later.
        send(MotionEvent.ACTION_DOWN, at, down)
        send(MotionEvent.ACTION_MOVE, at + by / 2, down + ms / 2)
        send(MotionEvent.ACTION_MOVE, at + by, down + ms - 5)
        send(MotionEvent.ACTION_UP, at + by, down + ms)
    }

    private fun settle() = SystemClock.sleep(1500)

    private fun dayAt(x: Float) = onMain { ColumnLayout.columnAt(model.columns(), x * model.columns().last().right)!!.day }

    private fun openInTheMiddle(days: Double): Int {
        show(days)
        val day = onMain { (model.span.start + model.span.dayCount / 2).toInt().also(model::open) }
        settle()
        return day
    }

    @Test fun aShortTouchOpensExactlyTheDayUnderIt() {
        for (x in listOf(0.05f, 0.15f, 0.9f, 0.97f)) {
            openInTheMiddle(14.0)
            val under = dayAt(x)
            touch(x)
            settle()
            assertEquals("at $x", under, onMain { model.openDay })
        }
    }

    @Test fun aShortTouchThatRollsIsStillATap() {
        openInTheMiddle(14.0)
        val under = dayAt(0.1f)
        touch(0.1f, ms = 90, roll = 13f)
        settle()
        assertEquals(under, onMain { model.openDay })
    }

    /** The second finger lands while the first tap's day is still opening and pushing the others aside. */
    @Test fun aSecondQuickTapPicksTheDayItLandedOn() {
        openInTheMiddle(14.0)
        touch(0.1f)
        SystemClock.sleep(60)
        val under = dayAt(0.9f)
        touch(0.9f)
        settle()
        assertEquals(under.toDouble(), onMain { model.openDay!! }.toDouble(), 1.0)
    }

    @Test fun aFingerThatRestsChangesNothing() {
        val day = openInTheMiddle(14.0)
        touch(0.1f, ms = 900)
        settle()
        assertEquals(day, onMain { model.openDay })
    }

    /** Only the distance counts: two days' worth of it, from either side of the screen and over the open day itself. */
    @Test fun aSlideMovesOnFromTheOpenDayWhereverItStarts() {
        val perDay = 1f / 14
        for (from in listOf(0.2f, 0.5f, 0.7f)) {
            val day = openInTheMiddle(14.0)
            drag(listOf(from), listOf(from + 2.3f * perDay))
            assertEquals("later, from $from", day + 2, onMain { model.openDay })
        }
        val day = openInTheMiddle(14.0)
        drag(listOf(0.8f), listOf(0.8f - 2.3f * perDay))
        assertEquals("earlier", day - 2, onMain { model.openDay })
    }

    @Test fun aSlidePastTheLastDayTakesTheRangeAlong() {
        show(14.0)
        val before = onMain { model.span }
        val last = before.visibleDays.last
        onMain { model.open(last) }
        settle()
        drag(listOf(0.3f), listOf(0.3f + 3.3f / 14))
        val open = onMain { model.openDay!! }
        val after = onMain { model.span }
        assertEquals(last + 3, open)
        assertTrue("the open day is in view", open in after.visibleDays)
        assertEquals("whole days", Math.rint(after.start), after.start, 1e-6)
    }
}
