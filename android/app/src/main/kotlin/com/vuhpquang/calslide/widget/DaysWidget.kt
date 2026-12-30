package com.vuhpquang.calslide.widget

import android.appwidget.AppWidgetManager
import android.appwidget.AppWidgetProvider
import android.content.Context
import android.content.Intent
import android.os.Bundle
import com.vuhpquang.calslide.CalSlideApplication
import com.vuhpquang.calslide.core.WidgetDays
import com.vuhpquang.calslide.usage.Feature

/** The home-screen widget: five days, one of them open. Touching another opens it there; touching the open one opens CalSlide on it. */
class DaysWidget : AppWidgetProvider() {
    override fun onReceive(context: Context, intent: Intent) {
        val widgets = (context.applicationContext as CalSlideApplication).widgets
        val id = intent.getIntExtra(AppWidgetManager.EXTRA_APPWIDGET_ID, AppWidgetManager.INVALID_APPWIDGET_ID)
        val value = intent.getIntExtra(VALUE, 0)
        when (intent.action) {
            OPEN -> widgets.change(id) { days, today -> days.opening(value, today) }
            PAGE -> widgets.change(id) { days, _ -> days.paged(value) }
            TODAY -> widgets.change(id) { _, today -> WidgetDays.around(today) }
            TICK, Intent.ACTION_TIME_CHANGED, Intent.ACTION_TIMEZONE_CHANGED, Intent.ACTION_LOCALE_CHANGED -> {}
            else -> return super.onReceive(context, intent)
        }
        if (intent.action in listOf(OPEN, PAGE, TODAY)) (context.applicationContext as CalSlideApplication).usage.opened(Feature.Widget)
        redraw(context)
    }

    override fun onUpdate(context: Context, manager: AppWidgetManager, ids: IntArray) = redraw(context)
    override fun onAppWidgetOptionsChanged(context: Context, manager: AppWidgetManager, id: Int, options: Bundle) = redraw(context)
    override fun onDeleted(context: Context, ids: IntArray) = (context.applicationContext as CalSlideApplication).widgets.forget(ids)
    override fun onDisabled(context: Context) = (context.applicationContext as CalSlideApplication).widgets.stopWatching()

    /** Reading the calendars outlives onReceive: the broadcast is held open until the picture is there. */
    private fun redraw(context: Context) {
        val pending = goAsync()
        (context.applicationContext as CalSlideApplication).widgets.refresh { pending?.finish() }
    }

    companion object {
        const val OPEN = "com.vuhpquang.calslide.widget.OPEN"
        const val PAGE = "com.vuhpquang.calslide.widget.PAGE"
        const val TODAY = "com.vuhpquang.calslide.widget.TODAY"
        const val TICK = "com.vuhpquang.calslide.widget.TICK"
        const val VALUE = "value"
    }
}
