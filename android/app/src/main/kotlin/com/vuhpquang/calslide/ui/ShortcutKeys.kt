package com.vuhpquang.calslide.ui

import android.view.KeyEvent
import com.vuhpquang.calslide.CalSlideApplication
import com.vuhpquang.calslide.core.HourRange
import com.vuhpquang.calslide.core.Shortcut
import com.vuhpquang.calslide.data.MainView
import com.vuhpquang.calslide.timeline.DayModel
import com.vuhpquang.calslide.usage.Feature

/** `+` shows this share of the days, `−` its inverse (the Mac's). */
const val KEY_ZOOM = 0.8

/** Carries the activity's key presses to whatever screen is up. */
class ShortcutKeys {
    var handler: (Shortcut) -> Boolean = { false }
    /** The days have the focus. Elsewhere Space presses the button Tab stopped at. */
    var onDays = false
    private var taken = 0

    /** True when the key was a shortcut; its release is swallowed with it. */
    fun dispatch(event: KeyEvent): Boolean {
        if (event.action == KeyEvent.ACTION_UP) return (taken == event.keyCode).also { if (it) taken = 0 }
        if (event.action != KeyEvent.ACTION_DOWN || event.isMetaPressed) return false
        val shortcut = Shortcut.of(event.keyCode, event.isCtrlPressed, event.isAltPressed, event.isShiftPressed) ?: return false
        if (shortcut == Shortcut.DaySummary && !onDays) return false
        if (!handler(shortcut)) return false
        taken = event.keyCode
        return true
    }
}

/** What a shortcut does on the timeline; false leaves the key to Android. */
fun perform(key: Shortcut, app: CalSlideApplication): Boolean {
    val model = app.days
    val timeline = app.timeline
    val prefs = app.prefs
    val month = prefs.mainView == MainView.Month
    fun hours(range: HourRange): Boolean {
        if (prefs.mainView != MainView.Hours) return false
        prefs.hours = range
        return true
    }
    when (key) {
        Shortcut.Earlier -> model.page(-1)
        Shortcut.Later -> model.page(1)
        Shortcut.PreviousDay -> { model.step(-1); model.save() }
        Shortcut.NextDay -> { model.step(1); model.save() }
        Shortcut.Today -> model.goToday()
        Shortcut.PreviousWeek -> week(model, -1)
        Shortcut.NextWeek -> week(model, 1)
        Shortcut.ZoomIn -> if (month) return false else timeline.zoomBy(KEY_ZOOM)
        Shortcut.ZoomOut -> if (month) return false else timeline.zoomBy(1 / KEY_ZOOM)
        Shortcut.Days -> app.show(MainView.Days)
        Shortcut.Hours -> app.show(MainView.Hours)
        Shortcut.Month -> app.show(MainView.Month)
        Shortcut.TimeSlots -> app.show(if (prefs.mainView == MainView.Hours) MainView.Days else MainView.Hours)
        Shortcut.DaySummary -> if (model.summaryDay == null) model.showSummary() else model.closeSummary()
        Shortcut.Highlight -> app.highlights.create(model.indexer.date(model.openDay ?: model.todayIndex))
        Shortcut.EarlierStart -> return hours(prefs.hours.withStart(prefs.hours.start - 1))
        Shortcut.LaterStart -> return hours(prefs.hours.withStart(prefs.hours.start + 1))
        Shortcut.EarlierEnd -> return hours(prefs.hours.withEnd(prefs.hours.end - 1))
        Shortcut.LaterEnd -> return hours(prefs.hours.withEnd(prefs.hours.end + 1))
        Shortcut.Close -> return model.closeOne()
        Shortcut.Settings, Shortcut.Calendars -> return false
    }
    app.usage.opened(Feature.Shortcuts)
    return true
}

private fun week(model: DayModel, direction: Int) {
    model.reveal((model.openDay ?: (model.todayIndex - 7 * direction)) + 7 * direction)
    model.save()
}
