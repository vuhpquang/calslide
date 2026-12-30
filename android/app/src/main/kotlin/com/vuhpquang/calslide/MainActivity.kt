package com.vuhpquang.calslide

import android.animation.ValueAnimator
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.content.IntentFilter
import android.content.res.Configuration
import android.graphics.Color
import android.os.Bundle
import android.view.KeyEvent
import android.view.KeyboardShortcutGroup
import android.view.KeyboardShortcutInfo
import android.view.Menu
import androidx.activity.ComponentActivity
import androidx.activity.SystemBarStyle
import androidx.activity.compose.setContent
import androidx.activity.enableEdgeToEdge
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.setValue
import com.vuhpquang.calslide.core.Shortcut
import com.vuhpquang.calslide.data.Appearance
import com.vuhpquang.calslide.ui.CalSlideApp
import com.vuhpquang.calslide.ui.ShortcutKeys
import com.vuhpquang.calslide.ui.theme.CalSlideTheme
import com.vuhpquang.calslide.ui.theme.isDark

class MainActivity : ComponentActivity() {
    private val app get() = application as CalSlideApplication
    private var granted by mutableStateOf(false)
    private val keys = ShortcutKeys()
    /** The zone, the clock or the date changed while the timeline is on screen (travel, midnight). */
    private val clock = object : BroadcastReceiver() {
        override fun onReceive(context: Context, intent: Intent) = checkAccess()
    }

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        app.usage.start()
        if (savedInstanceState == null) arrive(intent)
        granted = app.provider.granted
        val night = resources.configuration.uiMode and Configuration.UI_MODE_NIGHT_MASK == Configuration.UI_MODE_NIGHT_YES
        bars(app.prefs.appearance == Appearance.Dark || (app.prefs.appearance == Appearance.System && night))
        setContent {
            val dark = isDark(app.prefs.appearance)
            LaunchedEffect(dark) { bars(dark) }
            CalSlideTheme(dark, app.prefs.accent) {
                CalSlideApp(app, granted, keys, onAccessChanged = ::checkAccess)
            }
        }
    }

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        arrive(intent)
    }

    /** The widget's open day was touched. Coming back through Recents replays that intent, and is no touch. */
    private fun arrive(intent: Intent) {
        if (intent.hasExtra(DAY) && intent.flags and Intent.FLAG_ACTIVITY_LAUNCHED_FROM_HISTORY == 0) app.arrive(intent.getIntExtra(DAY, 0))
    }

    /** Before Compose: it would spend ← and → on moving the focus. */
    override fun dispatchKeyEvent(event: KeyEvent): Boolean = keys.dispatch(event) || super.dispatchKeyEvent(event)

    /** Android's own list of shortcuts (Meta + /). */
    override fun onProvideKeyboardShortcuts(data: MutableList<KeyboardShortcutGroup>, menu: Menu?, deviceId: Int) {
        super.onProvideKeyboardShortcuts(data, menu, deviceId)
        data.add(KeyboardShortcutGroup(getString(R.string.app_name), Shortcut.entries.map {
            val held = (if (it.ctrl) KeyEvent.META_CTRL_ON else 0) or (if (it.alt) KeyEvent.META_ALT_ON else 0) or (if (it.shift) KeyEvent.META_SHIFT_ON else 0)
            // Most layouts have no key for "+", and Android leaves those out.
            if (it == Shortcut.ZoomIn) KeyboardShortcutInfo(it.label, '+', held) else KeyboardShortcutInfo(it.label, it.key, held)
        }))
    }

    private fun bars(dark: Boolean) {
        val style = if (dark) SystemBarStyle.dark(Color.TRANSPARENT) else SystemBarStyle.light(Color.TRANSPARENT, Color.TRANSPARENT)
        enableEdgeToEdge(statusBarStyle = style, navigationBarStyle = style)
        window.isNavigationBarContrastEnforced = false
    }

    override fun onStart() {
        super.onStart()
        for (m in listOf(app.timeline, app.grid)) m.reduceMotion = !ValueAnimator.areAnimatorsEnabled()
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
        app.days.save()
        app.usage.onBackground()
        app.widgets.refresh()
    }

    /** Access can be given or taken away in Android's settings while CalSlide is in the background. */
    private fun checkAccess() {
        val now = app.provider.granted
        val changed = now != granted
        granted = now
        if (!now) return
        app.store.observe()
        if (changed || !app.store.ready.value || app.store.zoneChanged) app.store.refresh()
        app.days.refreshDay()
    }

    companion object {
        /** The day to open, as `DayIndexer` counts them. */
        const val DAY = "day"
    }
}
