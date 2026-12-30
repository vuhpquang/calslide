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
import com.vuhpquang.calslide.core.GridSlide
import com.vuhpquang.calslide.core.Highlight
import com.vuhpquang.calslide.core.HighlightColor
import com.vuhpquang.calslide.data.MainView
import com.vuhpquang.calslide.timeline.Metrics
import org.junit.After
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Before
import org.junit.Test
import java.util.UUID

/** The fingers, for real: what `adb shell input` can't do (two of them) and what the slide must keep doing. */
class GestureTest {
    private val inst = InstrumentationRegistry.getInstrumentation()
    private val app get() = inst.targetContext.applicationContext as CalSlideApplication
    private val model get() = app.timeline
    private val width get() = inst.targetContext.resources.displayMetrics.widthPixels.toFloat()
    private val grid get() = app.grid
    private val density get() = inst.targetContext.resources.displayMetrics.density
    private var view = MainView.Days
    private var marks = emptyList<Highlight>()
    private var sidebar: Boolean? = null
    private val height get() = inst.targetContext.resources.displayMetrics.heightPixels.toFloat()

    @Before fun open() {
        inst.uiAutomation.grantRuntimePermission(inst.targetContext.packageName, Manifest.permission.READ_CALENDAR)
        val intent = Intent(inst.targetContext, MainActivity::class.java).addFlags(Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_CLEAR_TASK)
        view = app.prefs.mainView
        marks = app.prefs.highlights
        sidebar = app.prefs.sidebar
        inst.startActivitySync(intent)
        // Without the hours' column and the calendars the middle of the screen is the middle of the range.
        onMain { app.show(MainView.Days); app.prefs.sidebar = false; app.days.closeSummary() }
        SystemClock.sleep(2500)
    }

    @After fun putBack() = onMain {
        app.highlights.cancel()
        app.days.closeSummary()
        app.show(view)
        app.prefs.sidebar = sidebar
        app.prefs.highlights = marks
    }

    private fun <T> onMain(block: () -> T): T {
        var out: T? = null
        inst.runOnMainSync { out = block() }
        @Suppress("UNCHECKED_CAST") return out as T
    }

    /** Fingers go from [from] to [to] (x as shares of the width, at mid-height) in [steps]. */
    private fun drag(from: List<Float>, to: List<Float>, y: Float = 0.6f, steps: Int = 20, toY: Float = y) {
        val down = SystemClock.uptimeMillis()
        val n = from.size
        val props = Array(n) { i -> PointerProperties().apply { id = i; toolType = MotionEvent.TOOL_TYPE_FINGER } }
        fun send(action: Int, count: Int, f: Float) {
            val coords = Array(count) { i ->
                PointerCoords().apply { x = (from[i] + (to[i] - from[i]) * f) * width; this.y = (y + (toY - y) * f) * height; pressure = 1f; size = 1f }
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
    private fun touch(x: Float, ms: Long = 60, roll: Float = 0f, y: Float = 0.6f) {
        val at = x * width
        val by = roll * inst.targetContext.resources.displayMetrics.density
        val down = SystemClock.uptimeMillis()
        fun send(action: Int, px: Float, time: Long) {
            // Without a tool type Android calls it unknown, and only a finger is a finger to the timeline.
            val props = arrayOf(PointerProperties().apply { id = 0; toolType = MotionEvent.TOOL_TYPE_FINGER })
            val coords = arrayOf(PointerCoords().apply { this.x = px; this.y = y * height; pressure = 1f; size = 1f })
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

    // MARK: the summary and the highlights

    @Test fun theButtonOnTheOpenDayOpensItsSummary() {
        val day = openInTheMiddle(14.0)
        val at = inst.uiAutomation.days()
        val right = onMain { model.columns().first { it.day == day }.right }.toFloat()
        touch((at.left + (right - 26) * density) / width, y = (at.top + Metrics.HEADER * 0.52f * density) / height)
        settle()
        assertEquals(day, onMain { model.summaryDay })
        assertEquals("the day stays open behind it", day, onMain { model.openDay })
    }

    @Test fun aHighlightsLabelOpensItsEditor() {
        val day = openInTheMiddle(14.0)
        val mark = Highlight(UUID.randomUUID(), "Tết", HighlightColor.Orange, onMain { model.indexer.date(day) }, onMain { model.indexer.date(day) })
        onMain { app.prefs.highlights = listOf(mark) }
        settle()
        val at = inst.uiAutomation.days()
        val left = onMain { model.columns().first { it.day == day }.x }.toFloat()
        touch((at.left + (left + 24) * density) / width, y = (at.top + (Metrics.HEADER + Metrics.ALL_DAY_BAR / 2 + 2) * density) / height)
        settle()
        assertEquals(mark.id, onMain { app.highlights.draft?.id })
        assertEquals("the day under it stays as it was", day, onMain { model.openDay })
    }

    // MARK: the month grid

    /** The grid with the 15th open, a day with weeks above and below it. */
    private fun openMonth(): Int {
        onMain { app.show(MainView.Month); grid.goToday() }
        val day = onMain { grid.grid.monthDays.first + 14 }
        onMain { grid.open(day) }
        settle()
        return day
    }

    /** The middle of a day's date, as shares of the screen: a tile's events are taps of their own once it is open. */
    private fun cell(day: Int): Pair<Float, Float> {
        val at = inst.uiAutomation.days()
        return onMain {
            val layout = grid.layout()
            val p = layout.grid.position(day)!!
            val c = layout.columns[p.col]
            (at.left + (c.x + c.width / 2).toFloat() * density) / width to (at.top + (layout.rows[p.row].y + 14).toFloat() * density) / height
        }
    }

    private fun touchDay(day: Int, ms: Long = 60, roll: Float = 0f) = cell(day).let { (x, y) -> touch(x, ms, roll, y) }

    /** From a day's cell, [days] columns of the closed grid to the right and [dp] down. */
    private fun slideFrom(day: Int, days: Float, dp: Float) {
        val at = inst.uiAutomation.days()
        val (x, y) = cell(day)
        drag(listOf(x), listOf(x + days * at.width() / 7 / width), y, steps = 25, toY = y + dp * density / height)
    }

    @Test fun inTheGridAShortTouchOpensExactlyTheDayUnderIt() {
        val first = openMonth() - 14
        for (day in listOf(first, first + 9, first + 26, first + 13)) {
            touchDay(day)
            settle()
            assertEquals(day, onMain { grid.openDay })
        }
    }

    @Test fun inTheGridTouchingTheOpenDayClosesIt() {
        val day = openMonth()
        touchDay(day)
        settle()
        assertNull(onMain { grid.openDay })
        touchDay(day)
        settle()
        assertEquals(day, onMain { grid.openDay })
    }

    @Test fun inTheGridAFingerThatRestsChangesNothing() {
        val day = openMonth()
        touchDay(day - 7, ms = 900)
        settle()
        assertEquals(day, onMain { grid.openDay })
    }

    @Test fun inTheGridASidewaysSlideMovesByDaysFromTheOpenOne() {
        for (from in listOf(-14, 14, -5)) {
            val day = openMonth()
            val start = onMain { grid.grid.weeks[grid.grid.position(day + from)!!.row][2] }
            slideFrom(start, 2.2f, 0f)
            assertEquals("later, from $from", day + 2, onMain { grid.openDay })
        }
        val day = openMonth()
        slideFrom(onMain { grid.grid.weeks[0][5] }, -2.2f, 0f)
        assertEquals("earlier", day - 2, onMain { grid.openDay })
    }

    @Test fun inTheGridASlideUpOrDownMovesByWeeks() {
        var day = openMonth()
        slideFrom(day - 7, 0f, GridSlide.WEEK.toFloat() * 1.1f)
        assertEquals("down", day + 7, onMain { grid.openDay })
        day = openMonth()
        slideFrom(day + 7, 0f, -GridSlide.WEEK.toFloat() * 1.1f)
        assertEquals("up", day - 7, onMain { grid.openDay })
    }

    /** On the phone only: a tablet's day opens where it is and has no frame to read on in. */
    @Test fun insideTheOpenFrameUpAndDownNeverChangesTheDay() {
        val day = openMonth()
        val frame = onMain { grid.layout().rows.firstOrNull { it.frame > 0 } } ?: return
        val at = inst.uiAutomation.days()
        val y = (at.top + (frame.bottom + frame.frame * 0.75).toFloat() * density) / height
        drag(listOf(0.5f), listOf(0.5f), y, toY = y - 150 * density / height)
        assertEquals(day, onMain { grid.openDay })
        drag(listOf(0.3f), listOf(0.3f + 1.2f / 7), y)
        assertEquals("sideways still goes on", day + 1, onMain { grid.openDay })
    }

    @Test fun twoFingersTurnTheMonthOnce() {
        openMonth()
        val month = onMain { grid.grid.month }
        drag(listOf(0.7f, 0.85f), listOf(0.2f, 0.35f))
        assertEquals(month.plusMonths(1), onMain { grid.grid.month })
        drag(listOf(0.2f, 0.35f), listOf(0.7f, 0.85f))
        assertEquals(month, onMain { grid.grid.month })
    }

    @Test fun theOpenDayGoesAlongFromViewToView() {
        val day = openMonth()
        onMain { app.show(MainView.Hours) }
        settle()
        assertEquals(day, onMain { app.days.openDay })
        assertTrue(onMain { day in model.span.visibleDays })
        onMain { app.show(MainView.Month) }
        settle()
        assertEquals(day, onMain { app.days.openDay })
    }
}
