package com.vuhpquang.calslide.ui

import androidx.activity.compose.PredictiveBackHandler
import androidx.compose.animation.AnimatedVisibility
import androidx.compose.animation.fadeIn
import androidx.compose.animation.fadeOut
import androidx.compose.animation.slideInHorizontally
import androidx.compose.animation.slideOutHorizontally
import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.focusGroup
import androidx.compose.foundation.focusable
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.WindowInsets
import androidx.compose.foundation.layout.WindowInsetsSides
import androidx.compose.foundation.layout.fillMaxHeight
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.only
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.safeDrawing
import androidx.compose.foundation.layout.safeDrawingPadding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.widthIn
import androidx.compose.foundation.layout.windowInsetsPadding
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.verticalScroll
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.automirrored.outlined.KeyboardArrowLeft
import androidx.compose.material.icons.automirrored.outlined.KeyboardArrowRight
import androidx.compose.material.icons.filled.ArrowDropDown
import androidx.compose.material.icons.outlined.Check
import androidx.compose.material.icons.outlined.Checklist
import androidx.compose.material.icons.outlined.Schedule
import androidx.compose.material.icons.outlined.Settings
import androidx.compose.material.icons.outlined.Today
import androidx.compose.material.icons.outlined.ZoomIn
import androidx.compose.material.icons.outlined.ZoomOut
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
import androidx.compose.material3.SegmentedButton
import androidx.compose.material3.SegmentedButtonDefaults
import androidx.compose.material3.SingleChoiceSegmentedButtonRow
import androidx.compose.material3.SnackbarDuration
import androidx.compose.material3.SnackbarHost
import androidx.compose.material3.SnackbarHostState
import androidx.compose.material3.SnackbarResult
import androidx.compose.material3.Surface
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.material3.TooltipAnchorPosition
import androidx.compose.material3.TooltipBox
import androidx.compose.material3.TooltipDefaults
import androidx.compose.material3.rememberTooltipState
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.SideEffect
import androidx.compose.runtime.collectAsState
import androidx.compose.runtime.derivedStateOf
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableFloatStateOf
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.runtime.snapshotFlow
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.focus.FocusRequester
import androidx.compose.ui.focus.focusProperties
import androidx.compose.ui.focus.focusRequester
import androidx.compose.ui.focus.onFocusChanged
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.graphicsLayer
import androidx.compose.ui.graphics.vector.ImageVector
import androidx.compose.ui.input.pointer.PointerEventPass
import androidx.compose.ui.input.pointer.PointerEventType
import androidx.compose.ui.input.pointer.PointerType
import androidx.compose.ui.input.pointer.pointerInput
import androidx.compose.ui.layout.onSizeChanged
import androidx.compose.ui.platform.LocalConfiguration
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.platform.LocalFocusManager
import androidx.compose.ui.platform.LocalWindowInfo
import androidx.compose.ui.semantics.clearAndSetSemantics
import androidx.compose.ui.semantics.selected
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.rememberTextMeasurer
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import androidx.compose.ui.unit.toSize
import com.vuhpquang.calslide.CalSlideApplication
import com.vuhpquang.calslide.core.PalmGuard
import com.vuhpquang.calslide.core.Shortcut
import com.vuhpquang.calslide.core.WindowLayout
import com.vuhpquang.calslide.data.HighlightBook
import com.vuhpquang.calslide.data.MainView
import com.vuhpquang.calslide.timeline.DayModel
import com.vuhpquang.calslide.timeline.GridCanvas
import com.vuhpquang.calslide.timeline.Spots
import com.vuhpquang.calslide.timeline.TimelineCanvas
import com.vuhpquang.calslide.timeline.YearBand
import com.vuhpquang.calslide.timeline.ZoomPreset
import com.vuhpquang.calslide.usage.Feature
import kotlinx.coroutines.flow.first
import java.time.YearMonth
import java.time.format.TextStyle
import kotlin.math.floor

@Composable
fun CalSlideApp(app: CalSlideApplication, granted: Boolean, keys: ShortcutKeys, onAccessChanged: () -> Unit) {
    var settings by rememberSaveable { mutableStateOf(false) }
    var about by rememberSaveable { mutableStateOf(false) }
    var highlights by rememberSaveable { mutableStateOf(false) }
    var calendars by rememberSaveable { mutableStateOf(false) }
    var arrivals by rememberSaveable { mutableIntStateOf(app.arrivals) }
    if (arrivals != app.arrivals) LaunchedEffect(app.arrivals) {
        arrivals = app.arrivals
        settings = false
        about = false
        highlights = false
        calendars = false
        app.days.selected = null
    }
    val focusManager = LocalFocusManager.current
    val window = with(LocalDensity.current) { LocalWindowInfo.current.containerSize.toSize().toDpSize() }
    val width = window.width.value.toDouble()
    val height = window.height.value.toDouble()
    val layout = WindowLayout.of(width, height)
    // One column beside the days: the summary folds the calendars away and brings them back.
    val beside = layout == WindowLayout.Expanded && app.days.summaryDay != null
    val sidebar = WindowLayout.showsSidebar(width, height, app.prefs.sidebar) && !beside
    val toggleCalendars = {
        if (beside) app.days.closeSummary()
        if (layout == WindowLayout.Expanded) app.prefs.sidebar = !sidebar else calendars = !calendars
    }
    LaunchedEffect(layout == WindowLayout.Expanded, granted) {
        if (!granted) return@LaunchedEffect
        if (layout == WindowLayout.Expanded) {
            app.summaryBeside = true
            if (app.prefs.summaryColumn) {
                snapshotFlow { app.days.frame }.first { it > 0 } // the days are back where they were left
                app.days.restoreSummary()
            }
            snapshotFlow { app.days.summaryDay != null }.collect { app.prefs.summaryColumn = it }
        } else if (app.summaryBeside) {
            // The window lost the room: a column nobody asked to cover the days waits until there is room again.
            app.summaryBeside = false
            app.days.closeSummary()
        }
    }
    SideEffect {
        keys.handler = handler@{ key ->
            when {
                key == Shortcut.Close && about -> about = false
                key == Shortcut.Close && highlights -> highlights = false
                key == Shortcut.Close && settings -> settings = false
                settings || about || highlights -> return@handler false
                key == Shortcut.Settings -> { settings = true; app.usage.opened(Feature.Settings) }
                !granted -> return@handler false
                key == Shortcut.Calendars -> toggleCalendars()
                else -> return@handler perform(key, app)
            }
            true
        }
    }
    Surface(Modifier.fillMaxSize(), color = MaterialTheme.colorScheme.background) {
        // Under Settings neither the Tab key nor TalkBack finds it.
        LaunchedEffect(settings) { if (settings) focusManager.clearFocus(force = true) }
        Box(if (settings) Modifier.focusProperties { onEnter = { cancelFocusChange() } }.focusGroup().clearAndSetSemantics {} else Modifier) {
            MainScreen(
                app, granted, layout, sidebar, covered = settings, keys, onAccessChanged, onCalendars = toggleCalendars,
                onSettings = { settings = true; app.usage.opened(Feature.Settings) },
            )
        }
        if (calendars && layout != WindowLayout.Expanded) CalendarsSheet(app) { calendars = false }
        Pushed(settings, onBack = { settings = false }) {
            SettingsScreen(app, onHighlights = { highlights = true }, onAbout = { about = true }, onBack = { settings = false })
        }
        Pushed(highlights, onBack = { highlights = false }) { HighlightsScreen(app, onBack = { highlights = false }) }
        Pushed(about, onBack = { about = false }) { AboutScreen(app, onBack = { about = false }) }
        if (settings || layout == WindowLayout.Compact) app.highlights.draft?.let { HighlightSheet(app.highlights, it) }
        DeletedHighlight(app.highlights)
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

/** Says what was deleted, and takes it back. */
@Composable
private fun DeletedHighlight(book: HighlightBook) {
    val host = remember { SnackbarHostState() }
    val deleted = book.deleted
    LaunchedEffect(deleted) {
        if (deleted == null) return@LaunchedEffect
        val label = deleted.highlight.label
        val result = host.showSnackbar(if (label.isEmpty()) "Highlight deleted" else "“$label” deleted", "Undo", duration = SnackbarDuration.Long)
        if (result == SnackbarResult.ActionPerformed) book.undoDelete() else book.forgetDeleted()
    }
    Box(Modifier.fillMaxSize().safeDrawingPadding(), Alignment.BottomCenter) { SnackbarHost(host) }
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
private fun MainScreen(
    app: CalSlideApplication, granted: Boolean, layout: WindowLayout, sidebar: Boolean, covered: Boolean, keys: ShortcutKeys, onAccessChanged: () -> Unit,
    onCalendars: () -> Unit, onSettings: () -> Unit,
) {
    val timeline = app.timeline
    val grid = app.grid
    val view = app.prefs.mainView
    val month = view == MainView.Month
    val model: DayModel = if (month) grid else timeline
    val data by app.store.data.collectAsState()
    val ready by app.store.ready.collectAsState()
    val locale = LocalConfiguration.current.locales[0]
    val empty = granted && ready && data.calendars.isEmpty()
    /** The summary covers the days: an event picked in it comes up over it. */
    val over = layout != WindowLayout.Expanded && model.summaryDay != null
    val palm = remember { PalmGuard() }
    val spots = remember { Spots() }
    // The timeline has the focus until Tab takes it to a button, or the first key press would light one up.
    val focus = remember { FocusRequester() }
    LaunchedEffect(granted, empty, covered, month) { if (granted && !empty && !covered) focus.requestFocus() }
    val wide = LocalWindowInfo.current.containerSize.width >= with(LocalDensity.current) { WindowLayout.MEDIUM_FROM.dp.toPx() }
    val title by remember(model, locale, data.indexer) { derivedStateOf { model.title(data.indexer, locale) } }
    val shortTitle by remember(model, locale, data.indexer) { derivedStateOf { model.title(data.indexer, locale, short = true) } }
    val year by remember(model, data.indexer) {
        derivedStateOf { data.indexer.date(model.openDay ?: floor((model.from + model.until) / 2).toInt()).year }
    }
    LaunchedEffect(granted, model, data.indexer) {
        if (granted) snapshotFlow { model.visibleDays to year }.collect { (days, y) -> app.store.want(days, y) }
    }
    Column(
        Modifier.fillMaxSize().watchPen(palm).windowInsetsPadding(WindowInsets.safeDrawing.only(WindowInsetsSides.Top + WindowInsetsSides.Horizontal)),
    ) {
        Row(Modifier.fillMaxWidth().heightIn(min = 56.dp).padding(start = 8.dp, end = 4.dp), verticalAlignment = Alignment.CenterVertically) {
            if (granted && !empty) {
                if (layout == WindowLayout.Expanded) Toggle("Calendars", Icons.Outlined.Checklist, sidebar) { onCalendars() }
                if (layout != WindowLayout.Compact) {
                    Action("Earlier", Icons.AutoMirrored.Outlined.KeyboardArrowLeft) { model.page(-1) }
                    TextButton({ model.goToday() }) { Text("Today") }
                    Action("Later", Icons.AutoMirrored.Outlined.KeyboardArrowRight) { model.page(1) }
                }
                if (month) MonthMenu(title, shortTitle, grid.grid.month, Modifier.weight(1f)) { grid.go(it); grid.save() }
                else TitleMenu(title, "Change zoom", ZoomPreset.entries, { it.label }, null, Modifier.weight(1f), shortTitle) { timeline.zoomTo(it) }
                if (layout == WindowLayout.Compact) Action("Today", Icons.Outlined.Today) { model.goToday() }
                if (layout == WindowLayout.Compact) ViewMenu(view, app::show) else ViewSegments(view, names = layout == WindowLayout.Expanded, app::show)
                if (layout == WindowLayout.Expanded) {
                    val zoomsOut by remember { derivedStateOf { timeline.canZoomOut } }
                    val zoomsIn by remember { derivedStateOf { timeline.canZoomIn } }
                    Action("Zoom out", Icons.Outlined.ZoomOut, zoomsOut && !month) { timeline.zoomBy(1 / KEY_ZOOM) }
                    Action("Zoom in", Icons.Outlined.ZoomIn, zoomsIn && !month) { timeline.zoomBy(KEY_ZOOM) }
                } else {
                    Action("Calendars", Icons.Outlined.Checklist, onClick = onCalendars)
                }
            } else {
                Text("CalSlide", style = MaterialTheme.typography.titleLarge, fontWeight = FontWeight.SemiBold, modifier = Modifier.weight(1f).padding(start = 8.dp))
            }
            Action("Settings", Icons.Outlined.Settings, onClick = onSettings)
        }
        when {
            !granted -> AccessState(app.prefs, onAccessChanged)
            empty -> NoCalendars()
            else -> Row(Modifier.weight(1f).fillMaxWidth()) {
                if (sidebar) CalendarsSidebar(app)
                Column(Modifier.weight(1f).fillMaxHeight()) {
                    if (app.prefs.yearBand) YearBand(model, app.store, app.highlights, year, palm)
                    Box(Modifier.weight(1f).fillMaxWidth()) {
                        val fill = Modifier.fillMaxSize().focusRequester(focus).onFocusChanged { keys.onDays = it.isFocused }.focusable()
                        if (month) GridCanvas(grid, app.store, app.prefs, app.highlights, tiles = layout != WindowLayout.Compact, palm, spots, fill)
                        else TimelineCanvas(timeline, app.store, app.prefs, app.highlights, wide, palm, spots, fill)
                        if (layout != WindowLayout.Compact) {
                            if (spots.line == null && !over) model.selected?.let { event -> spots.event?.let { EventPopover(app, event, it) { model.selected = null } } }
                            if (!covered) app.highlights.draft?.let { draft -> spots.highlight?.let { HighlightPopover(app.highlights, draft, it) } }
                        }
                    }
                }
                if (layout == WindowLayout.Expanded) model.summaryDay?.let { DaySummaryColumn(app, model, it, spots) }
            }
        }
    }
    if (over) model.summaryDay?.let { DaySummarySheet(app, model, it) }
    if (layout == WindowLayout.Compact || over) model.selected?.let { event -> EventSheet(app, event) { model.selected = null } }
}

/** Notes the pen everywhere on the screen, before anything reacts to the hand holding it. */
private fun Modifier.watchPen(palm: PalmGuard) = pointerInput(palm) {
    awaitPointerEventScope {
        while (true) {
            val event = awaitPointerEvent(PointerEventPass.Initial)
            val pen = event.changes.firstOrNull { it.type == PointerType.Stylus || it.type == PointerType.Eraser } ?: continue
            // A pen that lifts either hovers next or is gone.
            val gone = !pen.pressed && (event.type == PointerEventType.Exit || event.type == PointerEventType.Release)
            if (gone) palm.penLeft(pen.uptimeMillis) else palm.penSeen(pen.uptimeMillis)
        }
    }
}

/** What is in view; tapping it offers the spans a pinch would reach, or the year's months. */
@Composable
private fun <T> TitleMenu(
    title: String, does: String, options: List<T>, label: (T) -> String, current: T?, modifier: Modifier, short: String = title, onPick: (T) -> Unit,
) {
    var open by remember { mutableStateOf(false) }
    var room by remember { mutableIntStateOf(Int.MAX_VALUE) }
    val style = MaterialTheme.typography.titleMedium.copy(fontSize = 18.sp, fontWeight = FontWeight.SemiBold)
    val measurer = rememberTextMeasurer()
    // The padding and the arrow take 36 dp.
    val fits = short == title || measurer.measure(title, style, maxLines = 1).size.width + with(LocalDensity.current) { 36.dp.roundToPx() } <= room
    Box(modifier.onSizeChanged { room = it.width }) {
        Row(
            Modifier.clip(RoundedCornerShape(12.dp)).clickable(onClickLabel = does) { open = true }
                .heightIn(min = 48.dp).padding(start = 8.dp, end = 4.dp),
            verticalAlignment = Alignment.CenterVertically,
        ) {
            Text(if (fits) title else short, style = style, maxLines = 1, overflow = TextOverflow.Ellipsis, modifier = Modifier.weight(1f, fill = false))
            Icon(Icons.Filled.ArrowDropDown, null, tint = MaterialTheme.colorScheme.onSurfaceVariant)
        }
        DropdownMenu(open, onDismissRequest = { open = false }) {
            for (o in options) Choice(label(o), null, o == current) { open = false; onPick(o) }
        }
    }
}

@Composable
private fun MonthMenu(title: String, short: String, month: YearMonth, modifier: Modifier, onPick: (YearMonth) -> Unit) {
    val locale = LocalConfiguration.current.locales[0]
    val months = remember(month.year) { (1..12).map { YearMonth.of(month.year, it) } }
    TitleMenu(title, "Change month", months, { it.month.getDisplayName(TextStyle.FULL_STANDALONE, locale).replaceFirstChar { c -> c.titlecase(locale) } }, month, modifier, short, onPick)
}

/** One entry of a menu; the one in use is marked. */
@Composable
private fun Choice(label: String, icon: ImageVector?, current: Boolean, onPick: () -> Unit) {
    val scheme = MaterialTheme.colorScheme
    val tint = if (current) scheme.primary else scheme.onSurfaceVariant
    DropdownMenuItem(
        text = { Text(label) }, onClick = onPick,
        modifier = Modifier.background(if (current) scheme.primaryContainer else Color.Transparent).semantics { selected = current },
        leadingIcon = icon?.let { { Icon(it, null, tint = tint) } },
        trailingIcon = if (current) { { Icon(Icons.Outlined.Check, null, tint = tint) } } else null,
    )
}

private val MainView.icon: ImageVector
    get() = when (this) {
        MainView.Days -> AppIcons.Days
        MainView.Hours -> Icons.Outlined.Schedule
        MainView.Month -> AppIcons.Month
    }

/** Days, hours or the month: the button wears the one in use. */
@Composable
private fun ViewMenu(view: MainView, onPick: (MainView) -> Unit) {
    var open by remember { mutableStateOf(false) }
    Box {
        Tip("View") { IconButton({ open = true }) { Icon(view.icon, "View, ${view.label}") } }
        DropdownMenu(open, onDismissRequest = { open = false }, Modifier.widthIn(min = 184.dp)) {
            for (v in MainView.entries) Choice(v.label, v.icon, v == view) { open = false; if (v != view) onPick(v) }
        }
    }
}

/** The three side by side, where the toolbar has the room; without their [names] in a narrow one. */
@OptIn(ExperimentalMaterial3Api::class)
@Composable
private fun ViewSegments(view: MainView, names: Boolean, onPick: (MainView) -> Unit) {
    val scheme = MaterialTheme.colorScheme
    SingleChoiceSegmentedButtonRow(Modifier.padding(horizontal = 8.dp)) {
        for (v in MainView.entries) {
            val current = v == view
            val icon = @Composable { Icon(v.icon, v.label.takeUnless { names }, Modifier.size(20.dp), tint = if (current) scheme.primary else scheme.onSurfaceVariant) }
            SegmentedButton(current, { if (!current) onPick(v) }, SegmentedButtonDefaults.itemShape(v.ordinal, MainView.entries.size), icon = { if (names) icon() }) {
                if (names) Text(v.label) else Tip(v.label) { icon() }
            }
        }
    }
}

@Composable
internal fun Action(label: String, icon: ImageVector, enabled: Boolean = true, onClick: () -> Unit) {
    Tip(label) { IconButton(onClick, enabled = enabled) { Icon(icon, label) } }
}

@Composable
private fun Toggle(label: String, icon: ImageVector, checked: Boolean, onChange: (Boolean) -> Unit) {
    Tip(label) {
        IconToggleButton(
            checked = checked, onCheckedChange = onChange,
            colors = IconButtonDefaults.iconToggleButtonColors(
                checkedContainerColor = MaterialTheme.colorScheme.primaryContainer, checkedContentColor = MaterialTheme.colorScheme.primary,
            ),
        ) { Icon(icon, label) }
    }
}

@OptIn(ExperimentalMaterial3Api::class)
@Composable
internal fun Tip(label: String, content: @Composable () -> Unit) {
    TooltipBox(
        TooltipDefaults.rememberTooltipPositionProvider(TooltipAnchorPosition.Below), { PlainTooltip { Text(label) } }, rememberTooltipState(),
        content = content,
    )
}
