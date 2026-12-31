package com.vuhpquang.calslide.ui

import android.text.format.DateFormat
import android.text.format.DateUtils
import androidx.compose.foundation.Image
import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.ColumnScope
import androidx.compose.foundation.layout.ExperimentalLayoutApi
import androidx.compose.foundation.layout.FlowRow
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.RowScope
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.requiredSize
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.widthIn
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.selection.toggleable
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.verticalScroll
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.automirrored.filled.ArrowBack
import androidx.compose.material.icons.automirrored.filled.KeyboardArrowRight
import androidx.compose.material.icons.filled.ArrowDropDown
import androidx.compose.material3.Button
import androidx.compose.material3.DropdownMenu
import androidx.compose.material3.DropdownMenuItem
import androidx.compose.material3.ExperimentalMaterial3Api
import androidx.compose.material3.HorizontalDivider
import androidx.compose.material3.Icon
import androidx.compose.material3.IconButton
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.OutlinedButton
import androidx.compose.material3.Scaffold
import androidx.compose.material3.SegmentedButton
import androidx.compose.material3.SegmentedButtonDefaults
import androidx.compose.material3.SingleChoiceSegmentedButtonRow
import androidx.compose.material3.Switch
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.material3.TopAppBar
import androidx.compose.material3.TopAppBarDefaults
import androidx.compose.runtime.Composable
import androidx.compose.runtime.collectAsState
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.platform.LocalConfiguration
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.platform.LocalUriHandler
import androidx.compose.ui.res.painterResource
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.heading
import androidx.compose.ui.semantics.selected
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import com.vuhpquang.calslide.BuildConfig
import com.vuhpquang.calslide.CalSlideApplication
import com.vuhpquang.calslide.R
import com.vuhpquang.calslide.core.HourRange
import com.vuhpquang.calslide.core.WorkingTime
import com.vuhpquang.calslide.data.Appearance
import com.vuhpquang.calslide.data.LaunchView
import com.vuhpquang.calslide.update.AppUpdater
import java.time.DayOfWeek
import java.time.LocalTime
import java.time.format.DateTimeFormatter
import java.time.format.TextStyle
import java.time.temporal.WeekFields
import java.util.Calendar

/** Settings: the app's own sections first, then Updates, then About (hub rule `app-shell.md`). */
@Composable
fun SettingsScreen(app: CalSlideApplication, onHighlights: () -> Unit, onAbout: () -> Unit, onBack: () -> Unit) {
    val prefs = app.prefs
    Page("Settings", onBack) {
        Section("General") {
            Line("Appearance") { Segments(Appearance.entries, prefs.appearance, { it.label }) { prefs.appearance = it } }
            AccentRow(prefs)
            Pick("On launch", LaunchView.entries, prefs.launchView, { it.label }) { prefs.launchView = it }
            Toggle("Year overview", prefs.yearBand) { prefs.yearBand = it }
            Link("Highlighted days", "${app.highlights.all.size}", onHighlights)
            HoursPick("Time slots from", prefs.hours.startOptions, prefs.hours.start) { prefs.hours = prefs.hours.withStart(it) }
            HoursPick("Time slots to", prefs.hours.endOptions, prefs.hours.end) { prefs.hours = prefs.hours.withEnd(it) }
        }
        Section("Today") {
            Toggle("Border", prefs.todayBorder) { prefs.todayBorder = it }
            Toggle("Background", prefs.todayBackground) { prefs.todayBackground = it }
            Toggle("Date badge", prefs.todayBadge) { prefs.todayBadge = it }
        }
        Section("Working time") {
            WorkDays(prefs.workingTime) { prefs.workingTime = it }
            val w = prefs.workingTime
            MinutesPick("From", (0 until w.end step WorkingTime.STEP).toList(), w.start) { prefs.workingTime = w.copy(start = it) }
            MinutesPick("To", (w.start + WorkingTime.STEP..1440 step WorkingTime.STEP).toList(), w.end) { prefs.workingTime = w.copy(end = it) }
            Toggle("Shade days off", prefs.shadeDaysOff) { prefs.shadeDaysOff = it }
            Toggle("Shade hours outside working time", prefs.shadeOffHours) { prefs.shadeOffHours = it }
        }
        Section("Updates") { Updates(app) }
        Section("About") {
            Link("About CalSlide", onClick = onAbout)
        }
    }
}

@Composable
fun AboutScreen(app: CalSlideApplication, onBack: () -> Unit) = Page("About", onBack) { About(app) }

@OptIn(ExperimentalMaterial3Api::class)
@Composable
internal fun Page(title: String, onBack: () -> Unit, actions: @Composable RowScope.() -> Unit = {}, content: @Composable ColumnScope.() -> Unit) {
    Scaffold(
        topBar = {
            TopAppBar(
                title = { Text(title, fontWeight = FontWeight.SemiBold) },
                navigationIcon = { IconButton(onBack) { Icon(Icons.AutoMirrored.Filled.ArrowBack, "Back") } },
                actions = actions,
                colors = TopAppBarDefaults.topAppBarColors(scrolledContainerColor = MaterialTheme.colorScheme.background),
            )
        },
    ) { padding ->
        Box(Modifier.fillMaxSize().padding(padding).verticalScroll(rememberScrollState()), contentAlignment = Alignment.TopCenter) {
            Column(Modifier.widthIn(max = 640.dp).fillMaxWidth().padding(bottom = 32.dp), content = content)
        }
    }
}

// MARK: rows

@Composable
private fun Section(title: String, content: @Composable ColumnScope.() -> Unit) {
    Text(
        title, Modifier.padding(start = 20.dp, end = 20.dp, top = 24.dp, bottom = 4.dp).semantics { heading() },
        style = MaterialTheme.typography.titleSmall, fontWeight = FontWeight.SemiBold, color = MaterialTheme.colorScheme.primary,
    )
    Column(content = content)
}

@OptIn(ExperimentalLayoutApi::class)
@Composable
private fun Line(label: String, control: @Composable () -> Unit) {
    FlowRow(
        Modifier.fillMaxWidth().heightIn(min = 56.dp).padding(horizontal = 20.dp, vertical = 6.dp),
        horizontalArrangement = Arrangement.SpaceBetween, itemVerticalAlignment = Alignment.CenterVertically,
    ) {
        Text(label, Modifier.padding(end = 16.dp), style = MaterialTheme.typography.bodyLarge)
        control()
    }
}

/** Opens a page of its own; [value] is what is on it. */
@Composable
private fun Link(label: String, value: String? = null, onClick: () -> Unit) {
    Row(
        Modifier.fillMaxWidth().clickable(onClick = onClick).heightIn(min = 56.dp).padding(horizontal = 20.dp),
        verticalAlignment = Alignment.CenterVertically,
    ) {
        Text(label, Modifier.weight(1f), style = MaterialTheme.typography.bodyLarge)
        if (value != null) Text(value, style = MaterialTheme.typography.bodyLarge, color = MaterialTheme.colorScheme.onSurfaceVariant)
        Icon(Icons.AutoMirrored.Filled.KeyboardArrowRight, null, tint = MaterialTheme.colorScheme.onSurfaceVariant)
    }
}

@Composable
private fun Toggle(label: String, on: Boolean, footnote: String? = null, enabled: Boolean = true, onChange: (Boolean) -> Unit) {
    Row(
        Modifier.fillMaxWidth().toggleable(on, enabled = enabled, role = Role.Switch, onValueChange = onChange)
            .heightIn(min = 56.dp).padding(horizontal = 20.dp, vertical = 8.dp),
        verticalAlignment = Alignment.CenterVertically,
    ) {
        Column(Modifier.weight(1f).padding(end = 16.dp)) {
            Text(label, style = MaterialTheme.typography.bodyLarge)
            if (footnote != null) Text(footnote, style = MaterialTheme.typography.bodySmall, color = MaterialTheme.colorScheme.onSurfaceVariant)
        }
        Switch(on, onCheckedChange = null, enabled = enabled)
    }
}

@OptIn(ExperimentalMaterial3Api::class)
@Composable
private fun <T> Segments(options: List<T>, value: T, label: (T) -> String, onPick: (T) -> Unit) {
    SingleChoiceSegmentedButtonRow {
        options.forEachIndexed { i, o ->
            SegmentedButton(o == value, { onPick(o) }, SegmentedButtonDefaults.itemShape(i, options.size), icon = {}) { Text(label(o)) }
        }
    }
}

@Composable
private fun <T> Pick(label: String, options: List<T>, value: T, text: (T) -> String, onPick: (T) -> Unit) {
    var open by remember { mutableStateOf(false) }
    Row(
        Modifier.fillMaxWidth().clickable(role = Role.DropdownList) { open = true }.heightIn(min = 56.dp).padding(horizontal = 20.dp),
        verticalAlignment = Alignment.CenterVertically,
    ) {
        Text(label, Modifier.weight(1f), style = MaterialTheme.typography.bodyLarge)
        Box {
            Row(verticalAlignment = Alignment.CenterVertically) {
                Text(text(value), style = MaterialTheme.typography.bodyLarge, color = MaterialTheme.colorScheme.primary)
                Icon(Icons.Filled.ArrowDropDown, null, tint = MaterialTheme.colorScheme.primary)
            }
            DropdownMenu(open, { open = false }) {
                for (o in options) DropdownMenuItem({ Text(text(o)) }, { open = false; onPick(o) })
            }
        }
    }
}

@Composable
private fun clockLabel(): (Int) -> String {
    val locale = LocalConfiguration.current.locales[0]
    val is24 = DateFormat.is24HourFormat(LocalContext.current)
    val format = remember(locale, is24) { DateTimeFormatter.ofPattern(if (is24) "HH:mm" else "h:mm a", locale) }
    return { minutes -> if (minutes == 1440 && is24) "24:00" else format.format(LocalTime.of(minutes / 60 % 24, minutes % 60)) }
}

@Composable
private fun HoursPick(label: String, options: List<Int>, value: Int, onPick: (Int) -> Unit) {
    val clock = clockLabel()
    Pick(label, options, value, { clock(it * 60) }, onPick)
}

@Composable
private fun MinutesPick(label: String, options: List<Int>, value: Int, onPick: (Int) -> Unit) = Pick(label, options, value, clockLabel(), onPick)

@Composable
private fun WorkDays(value: WorkingTime, onChange: (WorkingTime) -> Unit) {
    val locale = LocalConfiguration.current.locales[0]
    val first = WeekFields.of(locale).firstDayOfWeek
    Row(Modifier.fillMaxWidth().padding(horizontal = 16.dp, vertical = 4.dp), horizontalArrangement = Arrangement.spacedBy(4.dp)) {
        for (i in 0L until 7L) {
            val day: DayOfWeek = first.plus(i)
            val on = value.isWorkDay(day)
            Box(
                Modifier.weight(1f).heightIn(min = 48.dp).clip(RoundedCornerShape(12.dp))
                    .background(if (on) MaterialTheme.colorScheme.primary else MaterialTheme.colorScheme.surfaceContainerHigh)
                    .clickable { onChange(value.copy(days = if (on) value.days - day else value.days + day)) }
                    .semantics { contentDescription = day.getDisplayName(TextStyle.FULL, locale); selected = on },
                contentAlignment = Alignment.Center,
            ) {
                Text(
                    day.getDisplayName(TextStyle.SHORT, locale), style = MaterialTheme.typography.labelLarge, maxLines = 1,
                    color = if (on) MaterialTheme.colorScheme.onPrimary else MaterialTheme.colorScheme.onSurfaceVariant,
                )
            }
        }
    }
}

// MARK: updates

@Composable
private fun updateStatus(state: AppUpdater.State, version: String): String = when (state) {
    AppUpdater.State.Idle -> "Version $version"
    AppUpdater.State.Checking -> "Checking for updates…"
    AppUpdater.State.UpToDate -> "CalSlide is up to date"
    is AppUpdater.State.Available -> "Version ${state.release.version} is available"
    is AppUpdater.State.Downloading -> "Downloading ${state.percent}%"
    AppUpdater.State.Installing -> "Installing…"
    is AppUpdater.State.NeedsPermission -> "Allow CalSlide to install its update"
    is AppUpdater.State.Failed -> state.message
}

@Composable
private fun UpdateButton(app: CalSlideApplication, state: AppUpdater.State) {
    when (state) {
        is AppUpdater.State.Available, is AppUpdater.State.NeedsPermission -> Button({ app.updater.install() }) { Text("Install update") }
        AppUpdater.State.Checking, is AppUpdater.State.Downloading, AppUpdater.State.Installing -> OutlinedButton({}, enabled = false) { Text("Check for updates") }
        else -> OutlinedButton({ app.updater.checkNow() }) { Text("Check for updates") }
    }
}

@Composable
private fun Updates(app: CalSlideApplication) {
    val state by app.updater.state.collectAsState()
    val managed = remember { app.updater.managedByDepot }
    if (managed) {
        Line("Updates are managed by App Depot") { TextButton({ app.updater.openDepot() }) { Text("Open App Depot") } }
    } else {
        Line(updateStatus(state, app.updater.version)) { UpdateButton(app, state) }
        val last = app.prefs.lastUpdateCheck
        if (last > 0) {
            val ago = if (System.currentTimeMillis() - last < DateUtils.MINUTE_IN_MILLIS) "just now"
            else DateUtils.getRelativeTimeSpanString(last).toString().replaceFirstChar { it.lowercase() }
            Text(
                "Last checked $ago",
                Modifier.padding(horizontal = 20.dp), style = MaterialTheme.typography.bodySmall, color = MaterialTheme.colorScheme.onSurfaceVariant,
            )
        }
        (state as? AppUpdater.State.Available)?.release?.notes?.takeIf { it.isNotBlank() }?.let { ReleaseNotes(it, Modifier.padding(horizontal = 20.dp, vertical = 8.dp)) }
        Toggle("Check for updates automatically", app.prefs.autoCheck) { app.prefs.autoCheck = it }
    }
    Toggle(
        "Share anonymous usage data", app.prefs.shareUsage,
        footnote = "App launches, updates and the features you open, with the city your connection is in. Never anything from your calendars.",
    ) { app.usage.setEnabled(it) }
}

// MARK: about

/**
 * Author identity shared by all of the owner's apps: copied verbatim from app-shell's `Author`
 * (Sources/AppShellCore/Author.swift), hub rule `.claude/rules/app-shell.md`.
 */
object Author {
    const val NAME = "Ha Phung Quang Vu"
    const val WEBSITE = "https://vuhpquang.com"
    const val GITHUB = "https://github.com/vuhpquang"
    const val LINKEDIN = "https://www.linkedin.com/in/vuhpquang/"

    fun copyright(firstYear: Int, year: Int = Calendar.getInstance().get(Calendar.YEAR)): String =
        "© ${if (firstYear < year) "$firstYear–$year" else "$firstYear"} $NAME"
}

private const val REPO = "https://github.com/vuhpquang/calslide"
private const val FIRST_YEAR = 2026

@OptIn(ExperimentalLayoutApi::class)
@Composable
private fun About(app: CalSlideApplication) {
    val uri = LocalUriHandler.current
    val state by app.updater.state.collectAsState()
    val muted = MaterialTheme.colorScheme.onSurfaceVariant
    Column(Modifier.fillMaxWidth().padding(horizontal = 20.dp, vertical = 24.dp), horizontalAlignment = Alignment.CenterHorizontally, verticalArrangement = Arrangement.spacedBy(6.dp)) {
        Box(Modifier.size(80.dp).clip(RoundedCornerShape(22.dp)), contentAlignment = Alignment.Center) {
            // The adaptive icon's layers are 108 dp for a visible 72.
            Image(painterResource(R.drawable.ic_launcher_background), null, Modifier.requiredSize(120.dp))
            Image(painterResource(R.drawable.ic_launcher_foreground), null, Modifier.requiredSize(120.dp))
        }
        Text("CalSlide", Modifier.padding(top = 6.dp).semantics { heading() }, style = MaterialTheme.typography.headlineSmall, fontWeight = FontWeight.SemiBold)
        Text("Slide through your whole calendar at a glance", style = MaterialTheme.typography.bodyMedium, color = muted)
        Text("Version ${app.updater.version} (${BuildConfig.VERSION_CODE})", style = MaterialTheme.typography.bodyMedium, color = muted)
        if (!app.updater.managedByDepot) {
            if (state != AppUpdater.State.Idle) Text(updateStatus(state, app.updater.version), style = MaterialTheme.typography.bodyMedium)
            UpdateButton(app, state)
        }
        FlowRow(horizontalArrangement = Arrangement.Center) {
            TextButton({ app.updater.showWhatsNew() }) { Text("What's New") }
            TextButton({ uri.openUri("$REPO/issues/new") }) { Text("Report Issue") }
        }
        HorizontalDivider(Modifier.widthIn(max = 320.dp).padding(vertical = 8.dp))
        Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(8.dp)) {
            Image(painterResource(R.drawable.author_logo), null, Modifier.size(28.dp))
            Text("Made by ${Author.NAME}", style = MaterialTheme.typography.bodyLarge)
        }
        FlowRow(horizontalArrangement = Arrangement.Center) {
            TextButton({ uri.openUri(Author.WEBSITE) }) { Text("vuhpquang.com") }
            TextButton({ uri.openUri(Author.GITHUB) }) { Text("GitHub") }
            TextButton({ uri.openUri(Author.LINKEDIN) }) { Text("LinkedIn") }
            TextButton({ uri.openUri(REPO) }) { Text("Source code") }
        }
        Text(Author.copyright(FIRST_YEAR), style = MaterialTheme.typography.bodySmall, color = muted)
    }
}

/** Release notes: the `##` headings and `-` bullets the releases use. */
@Composable
fun ReleaseNotes(markdown: String, modifier: Modifier = Modifier) {
    Column(modifier, verticalArrangement = Arrangement.spacedBy(6.dp)) {
        for (raw in markdown.lines()) {
            val line = raw.trim().replace("**", "").replace("`", "")
            when {
                line.isEmpty() -> {}
                line.startsWith("#") -> Text(line.trimStart('#', ' '), style = MaterialTheme.typography.titleSmall, fontWeight = FontWeight.SemiBold)
                line.startsWith("- ") || line.startsWith("* ") -> Row {
                    Text("•", Modifier.padding(end = 8.dp))
                    Text(line.drop(2), style = MaterialTheme.typography.bodyMedium)
                }
                else -> Text(line, style = MaterialTheme.typography.bodyMedium)
            }
        }
    }
}
