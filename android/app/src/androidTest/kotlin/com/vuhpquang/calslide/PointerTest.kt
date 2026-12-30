package com.vuhpquang.calslide

import android.Manifest
import android.content.Intent
import android.os.ParcelFileDescriptor
import android.os.SystemClock
import android.view.InputDevice
import android.view.KeyEvent
import android.view.MotionEvent
import android.view.MotionEvent.PointerCoords
import android.view.MotionEvent.PointerProperties
import androidx.test.platform.app.InstrumentationRegistry
import com.vuhpquang.calslide.core.ColumnLayout
import com.vuhpquang.calslide.core.PalmGuard
import com.vuhpquang.calslide.data.MainView
import org.junit.After
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNotEquals
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Before
import org.junit.Test

/** A tablet's other inputs: the pen that hovers, the palm beside it, a mouse, a keyboard, and windows that change size. */
class PointerTest {
    private val inst = InstrumentationRegistry.getInstrumentation()
    private val app get() = inst.targetContext.applicationContext as CalSlideApplication
    private val model get() = app.timeline
    private val grid get() = app.grid
    private var view = MainView.Days
    private var sidebar: Boolean? = null
    private var width = 0f
    private var height = 0f

    @Before fun open() {
        inst.uiAutomation.grantRuntimePermission(inst.targetContext.packageName, Manifest.permission.READ_CALENDAR)
        window(1600, 1000, 160)
        view = app.prefs.mainView
        sidebar = app.prefs.sidebar
        inst.startActivitySync(Intent(inst.targetContext, MainActivity::class.java).addFlags(Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_CLEAR_TASK))
        // Without the hours and the calendars the middle of the screen is the middle of the days.
        onMain { app.show(MainView.Days); app.prefs.sidebar = false; model.closeSummary(); model.selected = null; model.goToday() }
        settle()
    }

    @After fun putBack() {
        if (hovering) pen(MotionEvent.ACTION_HOVER_EXIT, 0.5f)
        onMain { app.days.selected = null; app.days.closeSummary(); app.show(view); app.prefs.sidebar = sidebar }
        shell("wm size reset")
        shell("wm density reset")
    }

    private fun <T> onMain(block: () -> T): T {
        var out: T? = null
        inst.runOnMainSync { out = block() }
        @Suppress("UNCHECKED_CAST") return out as T
    }

    /** At least [ms], then until the timeline stands still: a loaded emulator draws a glide slower than real time. */
    private fun settle(ms: Long = 1500) {
        SystemClock.sleep(ms)
        val end = SystemClock.uptimeMillis() + 15_000
        var last = onMain { app.days.frame }
        while (SystemClock.uptimeMillis() < end) {
            SystemClock.sleep(250)
            val now = onMain { app.days.frame }
            if (now == last) return
            last = now
        }
    }

    private fun shell(command: String) =
        ParcelFileDescriptor.AutoCloseInputStream(inst.uiAutomation.executeShellCommand(command)).use { it.readBytes().decodeToString() }

    private fun window(w: Int, h: Int, dpi: Int) {
        shell("wm size ${w}x$h")
        shell("wm density $dpi")
        width = w.toFloat()
        height = h.toFloat()
        settle(2500)
    }

    private var downAt = 0L

    private fun send(tool: Int, source: Int, action: Int, x: Float, y: Float = 0.7f, setup: PointerCoords.() -> Unit = {}) {
        if (action == MotionEvent.ACTION_DOWN) downAt = SystemClock.uptimeMillis()
        val now = SystemClock.uptimeMillis()
        val props = arrayOf(PointerProperties().apply { id = 0; toolType = tool })
        val coords = arrayOf(PointerCoords().apply { this.x = x * width; this.y = y * height; pressure = 1f; size = 1f; setup() })
        val hovers = action == MotionEvent.ACTION_HOVER_ENTER || action == MotionEvent.ACTION_HOVER_MOVE || action == MotionEvent.ACTION_HOVER_EXIT
        val e = MotionEvent.obtain(if (hovers) now else downAt, now, action, 1, props, coords, 0, 0, 1f, 1f, if (source == InputDevice.SOURCE_STYLUS) 7 else 0, 0, source, 0)
        assertTrue("Android took the event", inst.uiAutomation.injectInputEvent(e, true))
        e.recycle()
        SystemClock.sleep(12)
    }

    /** Android refuses a stream that enters twice or never leaves. */
    private var hovering = false

    private fun pen(action: Int, x: Float, y: Float = 0.7f) {
        if (action == MotionEvent.ACTION_HOVER_ENTER) hovering = true
        if (action == MotionEvent.ACTION_HOVER_EXIT) hovering = false
        send(MotionEvent.TOOL_TYPE_STYLUS, InputDevice.SOURCE_STYLUS, action, x, y)
    }
    private fun finger(action: Int, x: Float, y: Float = 0.7f) = send(MotionEvent.TOOL_TYPE_FINGER, InputDevice.SOURCE_TOUCHSCREEN, action, x, y)

    private fun hoverTo(from: Float, to: Float, y: Float = 0.7f) {
        if (!hovering) pen(MotionEvent.ACTION_HOVER_ENTER, from, y)
        for (i in 1..20) pen(MotionEvent.ACTION_HOVER_MOVE, from + (to - from) * i / 20, y)
    }

    private fun swipe(from: Float, to: Float) {
        finger(MotionEvent.ACTION_DOWN, from)
        for (i in 1..20) finger(MotionEvent.ACTION_MOVE, from + (to - from) * i / 20)
        finger(MotionEvent.ACTION_UP, to)
    }

    private fun dayAt(x: Float) = onMain { ColumnLayout.columnAt(model.columns(), (x * width).toDouble())!!.day }

    @Test fun aHoveringPenOpensTheDayUnderItAndTakesItAlongWhenItLeaves() {
        hoverTo(0.2f, 0.6f)
        settle()
        val first = onMain { model.openDay }
        assertNotNull(first)
        assertEquals("the pen points at the open day", first, dayAt(0.6f))
        hoverTo(0.6f, 0.3f)
        settle()
        assertTrue(onMain { model.openDay!! } < first!!)
        pen(MotionEvent.ACTION_HOVER_EXIT, 0.3f)
        settle()
        assertNull("closed once the pen is away", onMain { model.openDay })
    }

    @Test fun aPenTapOpensAnEventAndTheDayWaitsForIt() {
        val today = onMain { model.todayIndex }
        val column = onMain { model.columns().first { it.day == today } }
        val x = ((column.x + column.width / 2) / width).toFloat()
        hoverTo(x, x, 0.35f)
        settle()
        assertEquals(today, onMain { model.openDay })
        pen(MotionEvent.ACTION_HOVER_EXIT, x, 0.35f)
        pen(MotionEvent.ACTION_DOWN, x, 0.35f)
        pen(MotionEvent.ACTION_UP, x, 0.35f)
        settle()
        assertNotNull(onMain { model.selected })
        assertEquals("the day stays while the details show", today, onMain { model.openDay })
        onMain { model.selected = null }
        settle()
        assertNull("the pen has left meanwhile", onMain { model.openDay })
    }

    /** Injected events all come from one device, so the palm lands just after the pen left (PalmGuardTest has the rest). */
    @Test fun aPalmBehindThePenMovesNothingAndAFingerWorksAfterwards() {
        hoverTo(0.5f, 0.6f)
        settle(600)
        val open = onMain { model.openDay }
        val span = onMain { model.span }
        pen(MotionEvent.ACTION_HOVER_EXIT, 0.6f)
        swipe(0.2f, 0.4f)
        assertTrue("no other day opens", onMain { model.openDay }.let { it == null || it == open })
        assertEquals(span, onMain { model.span })
        settle(PalmGuard.AFTER + 600)
        swipe(0.2f, 0.4f)
        settle()
        assertNotNull("a finger's day opens and stays", onMain { model.openDay })
        assertNotEquals(open, onMain { model.openDay })
    }

    @Test fun theWheelZoomsAroundTheMouse() {
        fun mouse(action: Int, setup: PointerCoords.() -> Unit = {}) = send(MotionEvent.TOOL_TYPE_MOUSE, InputDevice.SOURCE_MOUSE, action, 0.25f, 0.8f, setup)
        mouse(MotionEvent.ACTION_HOVER_ENTER)
        mouse(MotionEvent.ACTION_HOVER_MOVE)
        settle()
        val before = onMain { model.span }
        val under = before.start + before.dayCount * 0.25
        repeat(5) { mouse(MotionEvent.ACTION_SCROLL) { setAxisValue(MotionEvent.AXIS_VSCROLL, -1f) } }
        settle()
        val after = onMain { model.span }
        assertEquals("ten percent a notch", before.dayCount * 1.65, after.dayCount, 2.0)
        assertEquals("the date under the mouse stays", under, after.start + after.dayCount * 0.25, 1.5)
        mouse(MotionEvent.ACTION_HOVER_EXIT)
    }

    private fun press(key: Int, meta: Int = 0) {
        val now = SystemClock.uptimeMillis()
        for (action in listOf(KeyEvent.ACTION_DOWN, KeyEvent.ACTION_UP)) {
            inst.uiAutomation.injectInputEvent(KeyEvent(now, SystemClock.uptimeMillis(), action, key, 0, meta), true)
        }
        settle(900)
    }

    @Test fun theMacsKeys() {
        val today = onMain { model.todayIndex }
        val start = onMain { model.span }
        press(KeyEvent.KEYCODE_DPAD_RIGHT)
        assertEquals("a page later", start.start + start.dayCount, onMain { model.span.start }, 0.01)
        press(KeyEvent.KEYCODE_T)
        assertEquals(today, onMain { model.openDay })
        press(KeyEvent.KEYCODE_DPAD_RIGHT, KeyEvent.META_SHIFT_ON or KeyEvent.META_SHIFT_LEFT_ON)
        assertEquals(today + 1, onMain { model.openDay })
        press(KeyEvent.KEYCODE_EQUALS)
        assertTrue(onMain { model.span.dayCount } < start.dayCount)
        press(KeyEvent.KEYCODE_ESCAPE)
        assertNull(onMain { model.openDay })
    }

    @Test fun aWindowThatShrinksAndGrowsBackShowsTheSameDays() {
        onMain { model.open(model.todayIndex + 3) }
        settle()
        val open = onMain { model.openDay }
        val span = onMain { model.span }
        window(900, 1000, 160)
        assertEquals("still wide: nothing changes", span, onMain { model.span })
        window(480, 1000, 160)
        assertEquals("a split screen's third keeps the day", open, onMain { model.openDay })
        assertTrue(onMain { open!! in model.span.visibleDays })
        window(1600, 1000, 160)
        assertEquals(open, onMain { model.openDay })
        assertEquals("the same days as before the split", span, onMain { model.span })
    }

    // MARK: the month grid and the summary

    private val ctrl = KeyEvent.META_CTRL_ON or KeyEvent.META_CTRL_LEFT_ON
    private val shift = KeyEvent.META_SHIFT_ON or KeyEvent.META_SHIFT_LEFT_ON

    private fun openMonth() {
        onMain { app.show(MainView.Month); grid.goToday() }
        settle()
    }

    /** A day's date in the grid, as shares of the window. */
    private fun tile(day: Int): Pair<Float, Float> {
        val at = inst.uiAutomation.days()
        return onMain {
            val layout = grid.layout()
            val p = layout.grid.position(day)!!
            val c = layout.columns[p.col]
            (at.left + (c.x + c.width / 2).toFloat()) / width to (at.top + (layout.rows[p.row].y + 14).toFloat()) / height
        }
    }

    @Test fun aHoveringPenOpensTheTileUnderItAndClosesItWhenItLeaves() {
        openMonth()
        onMain { grid.close() }
        settle()
        val day = onMain { grid.grid.monthDays.first + 9 }
        val (x, y) = tile(day)
        hoverTo(x, x, y)
        settle()
        assertEquals(day, onMain { grid.openDay })
        pen(MotionEvent.ACTION_HOVER_EXIT, x, y)
        settle()
        assertNull(onMain { grid.openDay })
    }

    @Test fun aNotchOfTheWheelIsAMonth() {
        openMonth()
        val month = onMain { grid.grid.month }
        fun mouse(action: Int, setup: PointerCoords.() -> Unit = {}) = send(MotionEvent.TOOL_TYPE_MOUSE, InputDevice.SOURCE_MOUSE, action, 0.5f, 0.6f, setup)
        mouse(MotionEvent.ACTION_HOVER_ENTER)
        mouse(MotionEvent.ACTION_HOVER_MOVE)
        mouse(MotionEvent.ACTION_SCROLL) { setAxisValue(MotionEvent.AXIS_VSCROLL, -1f) }
        settle()
        assertEquals("down is later", month.plusMonths(1), onMain { grid.grid.month })
        repeat(2) { mouse(MotionEvent.ACTION_SCROLL) { setAxisValue(MotionEvent.AXIS_VSCROLL, 1f) } }
        settle()
        assertEquals(month.minusMonths(1), onMain { grid.grid.month })
        mouse(MotionEvent.ACTION_HOVER_EXIT)
    }

    @Test fun theKeysOfTheViews() {
        val today = onMain { model.todayIndex }
        press(KeyEvent.KEYCODE_3, ctrl)
        assertEquals(MainView.Month, onMain { app.prefs.mainView })
        press(KeyEvent.KEYCODE_T)
        press(KeyEvent.KEYCODE_DPAD_DOWN, shift)
        assertEquals("a week later", today + 7, onMain { grid.openDay })
        press(KeyEvent.KEYCODE_DPAD_LEFT, shift)
        assertEquals(today + 6, onMain { grid.openDay })
        val month = onMain { grid.grid.month }
        press(KeyEvent.KEYCODE_DPAD_RIGHT)
        assertEquals(month.plusMonths(1), onMain { grid.grid.month })
        press(KeyEvent.KEYCODE_2, ctrl)
        assertEquals(MainView.Hours, onMain { app.prefs.mainView })
        press(KeyEvent.KEYCODE_1, ctrl)
        assertEquals(MainView.Days, onMain { app.prefs.mainView })
    }

    @Test fun theSummaryStandsBesideTheDaysAndFollowsThem() {
        onMain { app.prefs.sidebar = true }
        settle()
        val whole = inst.uiAutomation.days().width()
        val today = onMain { model.todayIndex }
        onMain { model.showSummary() }
        settle()
        val days = inst.uiAutomation.days()
        assertEquals("360 dp of its own, on the right", width - 360, days.right.toFloat(), 1f)
        assertEquals("the calendars make way", 0, days.left)
        assertTrue(days.width() != whole)
        press(KeyEvent.KEYCODE_DPAD_RIGHT, shift)
        assertEquals(today + 1, onMain { model.summaryDay })
        press(KeyEvent.KEYCODE_ESCAPE)
        assertNull(onMain { model.summaryDay })
        settle()
        assertEquals("and come back", whole, inst.uiAutomation.days().width())
    }

    @Test fun aWindowThatShrinksKeepsTheMonthAndItsOpenDay() {
        openMonth()
        val day = onMain { grid.grid.monthDays.first + 9 }
        onMain { grid.open(day) }
        settle()
        window(480, 1000, 160)
        assertEquals(day, onMain { grid.openDay })
        assertTrue("the phone's open week", onMain { grid.layout().rows.any { it.frame > 0 } })
        window(1600, 1000, 160)
        assertEquals(day, onMain { grid.openDay })
        assertTrue("tiles again", onMain { grid.layout().rows.none { it.frame > 0 } })
    }
}
