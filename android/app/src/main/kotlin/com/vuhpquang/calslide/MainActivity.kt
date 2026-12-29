package com.vuhpquang.calslide

import android.animation.ValueAnimator
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.content.IntentFilter
import android.content.res.Configuration
import android.graphics.Color
import android.os.Bundle
import androidx.activity.ComponentActivity
import androidx.activity.SystemBarStyle
import androidx.activity.compose.setContent
import androidx.activity.enableEdgeToEdge
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.setValue
import com.vuhpquang.calslide.data.Appearance
import com.vuhpquang.calslide.ui.CalSlideApp
import com.vuhpquang.calslide.ui.theme.CalSlideTheme
import com.vuhpquang.calslide.ui.theme.isDark

class MainActivity : ComponentActivity() {
    private val app get() = application as CalSlideApplication
    private var granted by mutableStateOf(false)
    /** The zone, the clock or the date changed while the timeline is on screen (travel, midnight). */
    private val clock = object : BroadcastReceiver() {
        override fun onReceive(context: Context, intent: Intent) = checkAccess()
    }

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        granted = app.provider.granted
        val night = resources.configuration.uiMode and Configuration.UI_MODE_NIGHT_MASK == Configuration.UI_MODE_NIGHT_YES
        bars(app.prefs.appearance == Appearance.Dark || (app.prefs.appearance == Appearance.System && night))
        setContent {
            val dark = isDark(app.prefs.appearance)
            LaunchedEffect(dark) { bars(dark) }
            CalSlideTheme(dark) {
                CalSlideApp(app, granted, onAccessChanged = ::checkAccess)
            }
        }
    }

    private fun bars(dark: Boolean) {
        val style = if (dark) SystemBarStyle.dark(Color.TRANSPARENT) else SystemBarStyle.light(Color.TRANSPARENT, Color.TRANSPARENT)
        enableEdgeToEdge(statusBarStyle = style, navigationBarStyle = style)
        window.isNavigationBarContrastEnforced = false
    }

    override fun onStart() {
        super.onStart()
        app.timeline.reduceMotion = !ValueAnimator.areAnimatorsEnabled()
        checkAccess()
        val changes = IntentFilter(Intent.ACTION_TIMEZONE_CHANGED)
        changes.addAction(Intent.ACTION_TIME_CHANGED)
        changes.addAction(Intent.ACTION_DATE_CHANGED)
        registerReceiver(clock, changes, RECEIVER_NOT_EXPORTED)
        app.updater.onForeground()
    }

    /** In split screen, Android's settings can change the permission without CalSlide ever stopping. */
    override fun onResume() {
        super.onResume()
        if (app.provider.granted != granted) checkAccess()
    }

    override fun onStop() {
        super.onStop()
        unregisterReceiver(clock)
        app.timeline.save()
        app.usage.onBackground()
    }

    /** Access can be given or taken away in Android's settings while CalSlide is in the background. */
    private fun checkAccess() {
        val now = app.provider.granted
        val changed = now != granted
        granted = now
        if (!now) return
        app.store.observe()
        if (changed || !app.store.ready.value || app.store.zoneChanged) app.store.refresh()
        app.timeline.refreshDay()
    }
}
