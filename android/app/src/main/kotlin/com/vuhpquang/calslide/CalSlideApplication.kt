package com.vuhpquang.calslide

import android.app.Application
import android.content.res.Configuration
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.setValue
import com.vuhpquang.calslide.data.CalendarProvider
import com.vuhpquang.calslide.data.CalendarStore
import com.vuhpquang.calslide.data.HighlightBook
import com.vuhpquang.calslide.data.MainView
import com.vuhpquang.calslide.data.Prefs
import com.vuhpquang.calslide.timeline.DayModel
import com.vuhpquang.calslide.timeline.GridModel
import com.vuhpquang.calslide.timeline.TimelineModel
import com.vuhpquang.calslide.update.AppUpdater
import com.vuhpquang.calslide.usage.Feature
import com.vuhpquang.calslide.usage.Usage
import com.vuhpquang.calslide.widget.Widgets
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.SupervisorJob

/** One of everything, for the life of the process. */
class CalSlideApplication : Application() {
    val scope = CoroutineScope(SupervisorJob() + Dispatchers.Main.immediate)
    val prefs by lazy { Prefs(this) }
    val provider by lazy { CalendarProvider(this) }
    val store by lazy { CalendarStore(provider, prefs, scope) }
    val usage by lazy { Usage(this, prefs, scope) }
    val timeline by lazy { TimelineModel(prefs, store, usage::opened) }
    val grid by lazy { GridModel(prefs, store, usage::opened) }
    /** The view that is up. */
    val days: DayModel get() = if (prefs.mainView == MainView.Month) grid else timeline
    val highlights by lazy { HighlightBook(prefs, usage::opened) }
    val widgets by lazy { Widgets(this) }
    val updater by lazy { AppUpdater(this, prefs, scope) }

    /** The summary that shows stands beside the days, not over them. */
    var summaryBeside = false

    fun show(view: MainView) {
        val before = days
        prefs.mainView = view
        if (days !== before) days.takeOver(before)
        usage.opened(
            when (view) {
                MainView.Days -> Feature.ViewDays
                MainView.Hours -> Feature.TimeSlots
                MainView.Month -> Feature.ViewMonth
            },
        )
    }

    /** Goes up when something outside the app, the widget, asks for a day: whatever covers the days makes way. */
    var arrivals by mutableIntStateOf(0)
        private set

    fun arrive(day: Int) {
        arrivals++
        days.arrive(day)
    }

    /** Dark or light, the font size, the language: the widget's picture has all of them in it. */
    override fun onConfigurationChanged(newConfig: Configuration) {
        super.onConfigurationChanged(newConfig)
        widgets.refresh()
    }
}
