package com.vuhpquang.calslide

import android.Manifest
import android.content.Intent
import android.os.Bundle
import android.os.Handler
import android.os.HandlerThread
import android.os.SystemClock
import android.view.FrameMetrics
import android.view.Window
import androidx.test.platform.app.InstrumentationRegistry
import com.vuhpquang.calslide.data.MainView
import org.junit.After
import org.junit.Assert.assertTrue
import org.junit.Before
import org.junit.Test
import java.util.Collections

/**
 * The Mac's `CALSLIDE_BENCH` for the phone: a day slides open after another, back and forth, and every frame's time on
 * the main thread (motion, layout, recording the drawing) is counted. The grid has to keep up with the timeline.
 * Prints p50 / p95 per view. An emulator's GPU is a program, so what comes after the main thread isn't counted.
 */
class FrameTest {
    private val inst = InstrumentationRegistry.getInstrumentation()
    private val app get() = inst.targetContext.applicationContext as CalSlideApplication
    private lateinit var activity: MainActivity
    private var view = MainView.Days
    private var sidebar: Boolean? = null

    @Before fun open() {
        inst.uiAutomation.grantRuntimePermission(inst.targetContext.packageName, Manifest.permission.READ_CALENDAR)
        view = app.prefs.mainView
        sidebar = app.prefs.sidebar
        activity = inst.startActivitySync(
            Intent(inst.targetContext, MainActivity::class.java).addFlags(Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_CLEAR_TASK),
        ) as MainActivity
        inst.runOnMainSync { app.prefs.sidebar = false; app.days.closeSummary() }
        SystemClock.sleep(2500)
    }

    @After fun putBack() = inst.runOnMainSync { app.show(view); app.prefs.sidebar = sidebar }

    /** p50 and p95 in ms over [SWEEPS] slides through two weeks. */
    private fun measure(which: MainView): Pair<Double, Double> {
        inst.runOnMainSync { app.show(which); app.days.goToday() }
        SystemClock.sleep(2000)
        val frames = Collections.synchronizedList(ArrayList<Double>())
        val listener = Window.OnFrameMetricsAvailableListener { _, m, _ ->
            val ns = m.getMetric(FrameMetrics.ANIMATION_DURATION) + m.getMetric(FrameMetrics.LAYOUT_MEASURE_DURATION) + m.getMetric(FrameMetrics.DRAW_DURATION)
            if (m.getMetric(FrameMetrics.FIRST_DRAW_FRAME) == 0L) frames.add(ns / 1e6)
        }
        val thread = HandlerThread("frames").apply { start() }
        inst.runOnMainSync { activity.window.addOnFrameMetricsAvailableListener(listener, Handler(thread.looper)) }
        repeat(SWEEPS) { sweep ->
            repeat(DAYS) {
                inst.runOnMainSync { app.days.step(if (sweep % 2 == 0) 1 else -1) }
                SystemClock.sleep(60)
            }
        }
        inst.runOnMainSync { activity.window.removeOnFrameMetricsAvailableListener(listener) }
        thread.quitSafely()
        val sorted = frames.toList().sorted()
        assertTrue("$which drew ${sorted.size} frames", sorted.size > 50)
        val result = sorted[sorted.size / 2] to sorted[sorted.size * 95 / 100]
        inst.sendStatus(0, Bundle().apply { putString("frames", "%s: p50 %.1f ms, p95 %.1f ms (%d frames)".format(which, result.first, result.second, sorted.size)) })
        return result
    }

    @Test fun theGridSlidesAsSmoothlyAsTheTimeline() {
        measure(MainView.Days) // warm up
        val days = measure(MainView.Days)
        val hours = measure(MainView.Hours)
        val month = measure(MainView.Month)
        val slowest = maxOf(days.second, hours.second)
        assertTrue("grid p95 ${month.second} ms, timeline $slowest ms", month.second <= slowest * 1.5 + 1)
    }

    private companion object {
        const val SWEEPS = 6
        const val DAYS = 14
    }
}
