package com.vuhpquang.calslide

import android.app.Application
import com.vuhpquang.calslide.data.CalendarProvider
import com.vuhpquang.calslide.data.CalendarStore
import com.vuhpquang.calslide.data.HighlightBook
import com.vuhpquang.calslide.data.Prefs
import com.vuhpquang.calslide.timeline.TimelineModel
import com.vuhpquang.calslide.update.AppUpdater
import com.vuhpquang.calslide.usage.Usage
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
    val highlights by lazy { HighlightBook(prefs, usage::opened) }
    val updater by lazy { AppUpdater(this, prefs, scope) }

    override fun onCreate() {
        super.onCreate()
        usage.start()
    }
}
