package com.vuhpquang.calslide.ui

import androidx.activity.compose.PredictiveBackHandler
import androidx.compose.animation.AnimatedVisibility
import androidx.compose.animation.fadeIn
import androidx.compose.animation.fadeOut
import androidx.compose.animation.slideInHorizontally
import androidx.compose.animation.slideOutHorizontally
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.WindowInsets
import androidx.compose.foundation.layout.WindowInsetsSides
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.only
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.safeDrawing
import androidx.compose.foundation.layout.windowInsetsPadding
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.verticalScroll
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.filled.ArrowDropDown
import androidx.compose.material.icons.outlined.Checklist
import androidx.compose.material.icons.outlined.Schedule
import androidx.compose.material.icons.outlined.Settings
import androidx.compose.material.icons.outlined.Today
import androidx.compose.material3.AlertDialog
import androidx.compose.material3.DropdownMenu
import androidx.compose.material3.DropdownMenuItem
import androidx.compose.material3.ExperimentalMaterial3Api
import androidx.compose.material3.Icon
import androidx.compose.material3.IconButton
import androidx.compose.material3.IconToggleButton
import androidx.compose.material3.IconButtonDefaults
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.PlainTooltip
import androidx.compose.material3.Surface
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.material3.TooltipAnchorPosition
import androidx.compose.material3.TooltipBox
import androidx.compose.material3.TooltipDefaults
import androidx.compose.material3.rememberTooltipState
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.collectAsState
import androidx.compose.runtime.derivedStateOf
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableFloatStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.runtime.snapshotFlow
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.graphicsLayer
import androidx.compose.ui.graphics.vector.ImageVector
import androidx.compose.ui.platform.LocalConfiguration
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import com.vuhpquang.calslide.CalSlideApplication
import com.vuhpquang.calslide.core.SpanTitle
import com.vuhpquang.calslide.timeline.TimelineCanvas
import com.vuhpquang.calslide.timeline.YearBand
import com.vuhpquang.calslide.timeline.ZoomPreset
import com.vuhpquang.calslide.usage.Feature
import kotlin.math.floor

@Composable
fun CalSlideApp(app: CalSlideApplication, granted: Boolean, onAccessChanged: () -> Unit) {
    var settings by rememberSaveable { mutableStateOf(false) }
    var about by rememberSaveable { mutableStateOf(false) }
    Surface(Modifier.fillMaxSize(), color = MaterialTheme.colorScheme.background) {
        MainScreen(app, granted, onAccessChanged, onSettings = { settings = true; app.usage.opened(Feature.Settings) })
        Pushed(settings, onBack = { settings = false }) {
            SettingsScreen(app, onAbout = { about = true }, onBack = { settings = false })
        }
        Pushed(about, onBack = { about = false }) { AboutScreen(app, onBack = { about = false }) }
        val news by app.updater.whatsNew.collectAsState()
        news?.let { n ->
            AlertDialog(
                onDismissRequest = app.updater::dismissWhatsNew,
                title = { Text("What's new in ${n.version}") },
                text = { ReleaseNotes(n.notes, Modifier.verticalScroll(rememberScrollState())) },
                confirmButton = { TextButton(onClick = app.updater::dismissWhatsNew) { Text("Done") } },
            )
        }
    }
}

/** A screen over the one below, following the back gesture. */
@Composable
private fun Pushed(visible: Boolean, onBack: () -> Unit, content: @Composable () -> Unit) {
    var back by remember { mutableFloatStateOf(0f) }
    AnimatedVisibility(visible, enter = slideInHorizontally { it / 6 } + fadeIn(), exit = slideOutHorizontally { it / 6 } + fadeOut()) {
        PredictiveBackHandler { progress ->
            try {
                progress.collect { back = it.progress }
                onBack()
            } finally {
                back = 0f
            }
        }
        Box(Modifier.fillMaxSize().graphicsLayer { translationX = back * 48.dp.toPx(); alpha = 1 - back * 0.3f }) { content() }
    }
}

@Composable
private fun MainScreen(app: CalSlideApplication, granted: Boolean, onAccessChanged: () -> Unit, onSettings: () -> Unit) {
    val model = app.timeline
    val data by app.store.data.collectAsState()
    val ready by app.store.ready.collectAsState()
    val locale = LocalConfiguration.current.locales[0]
    var calendars by rememberSaveable { mutableStateOf(false) }
    val title by remember(locale, data.indexer) { derivedStateOf { SpanTitle.make(model.span, data.indexer, locale, model.openDay) } }
    val year by remember(data.indexer) {
        derivedStateOf { data.indexer.date(model.openDay ?: floor(model.span.start + model.span.dayCount / 2).toInt()).year }
    }
    LaunchedEffect(granted, data.indexer) {
        if (granted) snapshotFlow { model.span.visibleDays to year }.collect { (days, y) -> app.store.want(days, y) }
    }
    val empty = granted && ready && data.calendars.isEmpty()

    Column(
        Modifier.fillMaxSize().windowInsetsPadding(WindowInsets.safeDrawing.only(WindowInsetsSides.Top + WindowInsetsSides.Horizontal)),
    ) {
        Row(Modifier.fillMaxWidth().heightIn(min = 56.dp).padding(start = 8.dp, end = 4.dp), verticalAlignment = Alignment.CenterVertically) {
            if (granted && !empty) {
                SpanMenu(title, Modifier.weight(1f)) { model.zoomTo(it) }
                Action("Today", Icons.Outlined.Today) { model.goToday() }
                Tip("Time slots") {
                    IconToggleButton(
                        checked = app.prefs.timeSlots, onCheckedChange = { app.prefs.timeSlots = it; app.usage.opened(Feature.TimeSlots) },
                        colors = IconButtonDefaults.iconToggleButtonColors(
                            checkedContainerColor = MaterialTheme.colorScheme.primaryContainer, checkedContentColor = MaterialTheme.colorScheme.primary,
                        ),
                    ) { Icon(Icons.Outlined.Schedule, "Time slots") }
                }
                Action("Calendars", Icons.Outlined.Checklist) { calendars = true }
            } else {
                Text("CalSlide", style = MaterialTheme.typography.titleLarge, fontWeight = FontWeight.SemiBold, modifier = Modifier.weight(1f).padding(start = 8.dp))
            }
            Action("Settings", Icons.Outlined.Settings, onSettings)
        }
        when {
            !granted -> AccessState(app.prefs, onAccessChanged)
            empty -> NoCalendars()
            else -> {
                if (app.prefs.yearBand) YearBand(model, app.store, year)
                TimelineCanvas(model, app.store, app.prefs, Modifier.weight(1f).fillMaxWidth())
            }
        }
    }
    if (calendars) CalendarsSheet(app) { calendars = false }
    model.selected?.let { event -> EventSheet(app, event) { model.selected = null } }
}

/** The month in view; tapping it offers the spans a pinch would reach. */
@Composable
private fun SpanMenu(title: String, modifier: Modifier, onPick: (ZoomPreset) -> Unit) {
    var open by remember { mutableStateOf(false) }
    Box(modifier) {
        Row(
            Modifier.clip(RoundedCornerShape(12.dp)).clickable(onClickLabel = "Change zoom") { open = true }
                .heightIn(min = 48.dp).padding(start = 8.dp, end = 4.dp),
            verticalAlignment = Alignment.CenterVertically,
        ) {
            Text(title, style = MaterialTheme.typography.titleMedium, fontSize = 18.sp, fontWeight = FontWeight.SemiBold, maxLines = 1, overflow = TextOverflow.Ellipsis, modifier = Modifier.weight(1f, fill = false))
            Icon(Icons.Filled.ArrowDropDown, null, tint = MaterialTheme.colorScheme.onSurfaceVariant)
        }
        DropdownMenu(open, onDismissRequest = { open = false }) {
            for (p in ZoomPreset.entries) DropdownMenuItem(text = { Text(p.label) }, onClick = { open = false; onPick(p) })
        }
    }
}

@Composable
private fun Action(label: String, icon: ImageVector, onClick: () -> Unit) {
    Tip(label) { IconButton(onClick) { Icon(icon, label) } }
}

@OptIn(ExperimentalMaterial3Api::class)
@Composable
private fun Tip(label: String, content: @Composable () -> Unit) {
    TooltipBox(
        TooltipDefaults.rememberTooltipPositionProvider(TooltipAnchorPosition.Below), { PlainTooltip { Text(label) } }, rememberTooltipState(),
        content = content,
    )
}
