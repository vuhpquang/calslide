package com.vuhpquang.calslide.ui

import android.text.format.DateFormat
import androidx.compose.foundation.Canvas
import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.focusable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.BoxWithConstraints
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.ExperimentalLayoutApi
import androidx.compose.foundation.layout.FlowRow
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.RowScope
import androidx.compose.foundation.layout.fillMaxHeight
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.requiredHeight
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.lazy.rememberLazyListState
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.automirrored.outlined.KeyboardArrowLeft
import androidx.compose.material.icons.automirrored.outlined.KeyboardArrowRight
import androidx.compose.material.icons.automirrored.outlined.Label
import androidx.compose.material.icons.outlined.Close
import androidx.compose.material3.BottomSheetDefaults
import androidx.compose.material3.ExperimentalMaterial3Api
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.ModalBottomSheet
import androidx.compose.material3.Text
import androidx.compose.material3.rememberModalBottomSheetState
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.collectAsState
import androidx.compose.runtime.derivedStateOf
import androidx.compose.runtime.getValue
import androidx.compose.runtime.key
import androidx.compose.runtime.mutableLongStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.draw.drawBehind
import androidx.compose.ui.focus.FocusRequester
import androidx.compose.ui.focus.focusRequester
import androidx.compose.ui.geometry.CornerRadius
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.geometry.Rect
import androidx.compose.ui.geometry.Size
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.PathEffect
import androidx.compose.ui.graphics.drawscope.Stroke
import androidx.compose.ui.graphics.toArgb
import androidx.compose.ui.input.key.Key
import androidx.compose.ui.input.key.KeyEventType
import androidx.compose.ui.input.key.key
import androidx.compose.ui.input.key.onKeyEvent
import androidx.compose.ui.input.key.type
import androidx.compose.ui.layout.LayoutCoordinates
import androidx.compose.ui.layout.onGloballyPositioned
import androidx.compose.ui.platform.LocalConfiguration
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.semantics.clearAndSetSemantics
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.heading
import androidx.compose.ui.semantics.paneTitle
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.TextStyle
import androidx.compose.ui.text.drawText
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.rememberTextMeasurer
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import com.vuhpquang.calslide.CalSlideApplication
import com.vuhpquang.calslide.core.CalEvent
import com.vuhpquang.calslide.core.DayIndexer
import com.vuhpquang.calslide.core.DayRibbon
import com.vuhpquang.calslide.core.DaySummary
import com.vuhpquang.calslide.core.DurationText
import com.vuhpquang.calslide.core.Highlight
import com.vuhpquang.calslide.core.HighlightIndex
import com.vuhpquang.calslide.core.TimeText
import com.vuhpquang.calslide.core.WorkingTime
import com.vuhpquang.calslide.data.HighlightBook
import com.vuhpquang.calslide.timeline.DayModel
import com.vuhpquang.calslide.timeline.Spots
import com.vuhpquang.calslide.ui.theme.LocalPalette
import com.vuhpquang.calslide.ui.theme.Palette
import kotlinx.coroutines.delay
import java.time.format.DateTimeFormatter
import java.util.Locale

/** A day's summary over the days: its numbers, its hours as one band, and everything on it with the free gaps between. */
@OptIn(ExperimentalMaterial3Api::class)
@Composable
fun DaySummarySheet(app: CalSlideApplication, model: DayModel, day: Int) {
    ModalBottomSheet(
        model::closeSummary, sheetState = rememberModalBottomSheetState(skipPartiallyExpanded = true),
        // The title's buttons bring their own room, so the handle needs none under it.
        dragHandle = { Box(Modifier.height(28.dp), Alignment.Center) { BottomSheetDefaults.DragHandle(Modifier.requiredHeight(48.dp)) } },
    ) {
        // One height for every day, so ‹ and › stay under the finger.
        val focus = remember { FocusRequester() }
        LaunchedEffect(Unit) { focus.requestFocus() }
        Column(
            Modifier.fillMaxWidth().fillMaxHeight(0.88f).onKeyEvent {
                val by = when (it.key) { Key.DirectionLeft -> -1; Key.DirectionRight -> 1; else -> return@onKeyEvent false }
                if (it.type == KeyEventType.KeyDown) model.moveSummary(by)
                true
            }.focusRequester(focus).focusable(),
        ) {
            // The editor tints the days as it goes: they have to be seen.
            Summary(app, model, day, 20.dp, 48.dp, onMark = model::closeSummary, onEvent = { e, _ -> model.selected = e })
        }
    }
}

/** The same beside the days, where the window has the room: it changes as they slide. An event's popover opens at its line. */
@Composable
fun DaySummaryColumn(app: CalSlideApplication, model: DayModel, day: Int, spots: Spots) {
    var column by remember { mutableStateOf<LayoutCoordinates?>(null) }
    val density = LocalDensity.current
    val line = MaterialTheme.colorScheme.outlineVariant
    Box(Modifier.width(360.dp).fillMaxHeight().onGloballyPositioned { column = it }.drawBehind { drawLine(line, Offset.Zero, Offset(0f, size.height), 1f) }) {
        Column(Modifier.semantics { paneTitle = "Day summary" }) {
            Summary(app, model, day, 16.dp, 44.dp, onMark = {}, onClose = model::closeSummary, onEvent = { e, at ->
                spots.line = column?.takeIf { it.isAttached && at.isAttached }?.localBoundingBoxOf(at)?.let { with(density) { Rect(it.left.toDp().value, it.top.toDp().value, it.right.toDp().value, it.bottom.toDp().value) } }
                model.selected = e
            })
        }
        val at = spots.line
        val event = model.selected
        if (at != null && event != null) EventPopover(app, event, at) {
            spots.line = null
            model.selected = null
        }
    }
}

/** [edge] is the side margin; [onMark] runs before a highlight's editor opens. */
@Composable
private fun Summary(
    app: CalSlideApplication, model: DayModel, day: Int, edge: Dp, ribbon: Dp, onMark: () -> Unit, onClose: (() -> Unit)? = null, onEvent: (CalEvent, LayoutCoordinates) -> Unit,
) {
    val data by app.store.data.collectAsState()
    val locale = LocalConfiguration.current.locales[0]
    val is24 = DateFormat.is24HourFormat(LocalContext.current)
    val times = remember(locale, is24, data.indexer) { TimeText(locale, is24, data.indexer.zone) }
    val working = app.prefs.workingTime
    val isWorkDay = working.isWorkDay(data.indexer.date(day).dayOfWeek)
    val loaded = data.isLoaded(day)
    val summary = remember(data, day, working) {
        val events = data.day(day)
        DaySummary.make(day, events?.allDay.orEmpty() + events?.timed.orEmpty(), data.calendars, working, isWorkDay, data.indexer)
    }
    fun mark(edit: HighlightBook.() -> Unit) {
        onMark()
        app.highlights.edit()
    }
    Row(Modifier.fillMaxWidth().padding(start = edge, end = edge - 12.dp), verticalAlignment = Alignment.CenterVertically) {
        FirstThatFits(
            titles(data.indexer, day, model.todayIndex, locale), Modifier.weight(1f).semantics { heading() },
            MaterialTheme.typography.titleMedium.copy(fontSize = 18.sp, fontWeight = FontWeight.SemiBold),
        )
        Action("Previous day", Icons.AutoMirrored.Outlined.KeyboardArrowLeft) { model.moveSummary(-1) }
        Action("Next day", Icons.AutoMirrored.Outlined.KeyboardArrowRight) { model.moveSummary(1) }
        Action("Highlight day", Icons.AutoMirrored.Outlined.Label) { mark { create(data.indexer.date(day)) } }
        if (onClose != null) Action("Close", Icons.Outlined.Close, onClick = onClose)
    }
    val marks by remember(data.indexer) { derivedStateOf { HighlightIndex(app.highlights.shown, data.indexer) } }
    val list = key(day) { rememberLazyListState() }
    LazyColumn(Modifier.fillMaxWidth(), list, contentPadding = PaddingValues(bottom = 24.dp)) {
        val labelled = marks.on(day).filter { it.label.isNotEmpty() }
        if (labelled.isNotEmpty()) item { Labels(labelled, Modifier.padding(horizontal = edge)) { h -> mark { edit(h) } } }
        item { Stats(summary.takeIf { loaded }, Modifier.padding(horizontal = edge).padding(top = 8.dp)) }
        item { Ribbon(summary, working.takeIf { isWorkDay }, model.todayIndex, data.indexer, times, ribbon, Modifier.padding(horizontal = edge).padding(top = 16.dp)) }
        if (!loaded || summary.isEmpty) item {
            Text(
                if (loaded) "Nothing on this day" else "Loading…", Modifier.padding(horizontal = edge, vertical = 16.dp),
                style = MaterialTheme.typography.bodyMedium, color = MaterialTheme.colorScheme.onSurfaceVariant,
            )
        }
        if (summary.allDay.isNotEmpty()) {
            item { SectionTitle("All day", edge) }
            items(summary.allDay) { i -> EventLine(i.event, if (i.isSpanning) "Day ${i.dayNumber} of ${i.dayCount}" else null, edge, onEvent) }
        }
        if (summary.schedule.isNotEmpty()) {
            item { SectionTitle("Schedule", edge) }
            items(summary.schedule) { entry ->
                val range = times.range(entry.start, entry.end)
                when (entry) {
                    is DaySummary.Item -> EventLine(entry.event, range, edge, onEvent)
                    is DaySummary.Free -> FreeLine("Free $range", edge)
                }
            }
        }
        if (summary.byCalendar.isNotEmpty()) {
            item { SectionTitle("By calendar", edge) }
            items(summary.byCalendar) { (calendar, count) ->
                Line(Modifier.heightIn(min = 36.dp).semantics(mergeDescendants = true) {}, edge, { Swatch(calendar.color) }) {
                    Text(calendar.title, Modifier.weight(1f), style = MaterialTheme.typography.bodyMedium, maxLines = 1, overflow = TextOverflow.Ellipsis)
                    Text("$count", style = MaterialTheme.typography.bodyMedium, color = MaterialTheme.colorScheme.onSurfaceVariant)
                }
            }
        }
    }
}

/** The day's name, from its longest form to its shortest; the year only when it isn't this one. */
private fun titles(indexer: DayIndexer, day: Int, today: Int, locale: Locale): List<String> {
    val date = indexer.date(day)
    val year = if (date.year == indexer.date(today).year) "" else " yyyy"
    return listOf("EEEE d MMMM", "EEE d MMMM", "EEE d MMM").map {
        DateTimeFormatter.ofPattern(it + year, locale).format(date).replaceFirstChar { c -> c.titlecase(locale) }
    }
}

/** The first of [options] that takes one line; the last one is cut if even that doesn't. */
@Composable
internal fun FirstThatFits(options: List<String>, modifier: Modifier, style: TextStyle) {
    val measurer = rememberTextMeasurer()
    BoxWithConstraints(modifier) {
        val text = options.firstOrNull { measurer.measure(it, style, softWrap = false, maxLines = 1).size.width <= constraints.maxWidth } ?: options.last()
        Text(text, style = style, maxLines = 1, overflow = TextOverflow.Ellipsis)
    }
}

/** The day's highlights; a tap edits one. */
@OptIn(ExperimentalLayoutApi::class)
@Composable
private fun Labels(highlights: List<Highlight>, modifier: Modifier, onEdit: (Highlight) -> Unit) {
    val palette = LocalPalette.current
    FlowRow(modifier.fillMaxWidth(), horizontalArrangement = Arrangement.spacedBy(6.dp)) {
        for (h in highlights) {
            Box(Modifier.clickable(onClickLabel = "Edit highlight") { onEdit(h) }.heightIn(min = 40.dp), contentAlignment = Alignment.CenterStart) {
                val stripe = Color(palette.highlight(h.color))
                Text(
                    h.label,
                    Modifier.clip(RoundedCornerShape(5.dp)).background(Color(palette.pill(h.color)))
                        .drawBehind { drawRect(stripe, size = Size(3.dp.toPx(), size.height)) }.padding(start = 9.dp, end = 8.dp, top = 4.dp, bottom = 4.dp),
                    style = MaterialTheme.typography.bodySmall, fontWeight = FontWeight.SemiBold, maxLines = 1, overflow = TextOverflow.Ellipsis,
                )
            }
        }
    }
}

/** Spread over the line; what would come closer than this wraps. */
private val Apart = object : Arrangement.Horizontal by Arrangement.SpaceBetween {
    override val spacing = 16.dp
}

/** [summary] is null while the day's month is still being read. */
@OptIn(ExperimentalLayoutApi::class)
@Composable
private fun Stats(summary: DaySummary?, modifier: Modifier) {
    val free = summary?.freeWorkMinutes
    FlowRow(modifier.fillMaxWidth(), horizontalArrangement = Apart, verticalArrangement = Arrangement.spacedBy(8.dp)) {
        Stat(summary?.let { DurationText.of(it.busyMinutes) }, "busy")
        if (summary != null && free == null) Stat("Day off", "no working hours") else Stat(free?.let(DurationText::of), "free in working time")
        Stat(summary?.eventCount?.toString(), if (summary?.eventCount == 1) "event" else "events")
    }
}

@Composable
private fun Stat(value: String?, caption: String) {
    Column(Modifier.semantics(mergeDescendants = true) {}) {
        Text(value ?: "–", style = MaterialTheme.typography.titleLarge.copy(fontSize = 20.sp, lineHeight = 26.sp), fontWeight = FontWeight.SemiBold, maxLines = 1)
        Text(caption, style = MaterialTheme.typography.bodySmall, color = MaterialTheme.colorScheme.onSurfaceVariant, maxLines = 1)
    }
}

/** Midnight to midnight: working hours on a stronger ground, events in their calendars' colours, now as a line. */
@Composable
private fun Ribbon(summary: DaySummary, working: WorkingTime?, today: Int, indexer: DayIndexer, times: TimeText, height: Dp, modifier: Modifier) {
    val palette = LocalPalette.current
    val sheet = MaterialTheme.colorScheme.surfaceContainerLow.toArgb()
    val ground = if (palette.dark) Palette.mix(WHITE, sheet, 0.05f) else Palette.mix(BLACK, sheet, 0.06f)
    val work = if (palette.dark) Palette.mix(WHITE, sheet, 0.13f) else Palette.mix(palette.accent, sheet, 0.12f)
    val blocks = remember(summary, indexer) { DayRibbon.blocks(summary, 0.01, indexer) }
    var now by remember { mutableLongStateOf(System.currentTimeMillis()) }
    LaunchedEffect(Unit) {
        while (true) {
            now = System.currentTimeMillis()
            delay(60_000 - now % 60_000 + 50)
        }
    }
    val measurer = rememberTextMeasurer()
    val style = TextStyle(color = Color(palette.secondary), fontSize = 11.sp)
    // The labels a big font leaves no room for go first.
    val labels = remember(times, style) { listOf(12, 6, 18, 9).map { it / 24f to measurer.measure(times.hour(it), style, maxLines = 1, softWrap = false) } }
    Column(modifier.clearAndSetSemantics {}) {
        Canvas(Modifier.fillMaxWidth().height(height)) {
            val inset = 3.dp.toPx()
            drawRoundRect(Color(ground), cornerRadius = CornerRadius(8.dp.toPx()))
            if (working != null) {
                val left = size.width * working.start / 1440
                drawRect(Color(work), Offset(left, 0f), Size(size.width * working.end / 1440 - left, size.height))
            }
            for (b in blocks) {
                val lane = (size.height - inset * 2) / b.lanes
                val left = (b.from * size.width).toFloat()
                val width = ((b.to - b.from) * size.width).toFloat() - 1.dp.toPx()
                drawRoundRect(
                    Color(b.item.event.color), Offset(left, inset + b.lane * lane),
                    Size(width.coerceAtLeast(inset), lane - if (b.lanes > 1) 1.dp.toPx() else 0f), CornerRadius(3.dp.toPx()),
                )
            }
            if (summary.day == today) {
                val x = (DayRibbon.fraction(today, now, indexer) * size.width).toFloat()
                drawRoundRect(Color(palette.now), Offset(x - 1.dp.toPx(), -inset), Size(2.dp.toPx(), size.height + inset * 2), CornerRadius(1.dp.toPx()))
            }
        }
        Canvas(Modifier.fillMaxWidth().height(24.dp)) {
            val taken = ArrayList<ClosedFloatingPointRange<Float>>()
            for ((at, text) in labels) {
                val left = at * size.width - text.size.width / 2f
                val room = left - 4.dp.toPx()..left + text.size.width + 4.dp.toPx()
                if (taken.any { it.start < room.endInclusive && room.start < it.endInclusive }) continue
                taken.add(room)
                drawText(text, topLeft = Offset(left, 4.dp.toPx()))
            }
        }
    }
}

private const val WHITE = 0xFFFFFFFF.toInt()
private const val BLACK = 0xFF000000.toInt()

@Composable
private fun SectionTitle(text: String, edge: Dp) {
    Text(
        text, Modifier.padding(start = edge, end = edge, top = 12.dp, bottom = 4.dp).semantics { heading() },
        style = MaterialTheme.typography.titleSmall.copy(fontSize = 13.sp), fontWeight = FontWeight.SemiBold, color = MaterialTheme.colorScheme.primary,
    )
}

@Composable
private fun Line(modifier: Modifier, edge: Dp, mark: @Composable () -> Unit, content: @Composable RowScope.() -> Unit) {
    Row(
        modifier.fillMaxWidth().padding(horizontal = edge), verticalAlignment = Alignment.CenterVertically,
        horizontalArrangement = Arrangement.spacedBy(14.dp),
    ) {
        mark()
        content()
    }
}

@Composable
private fun Swatch(color: Int) = Box(Modifier.size(12.dp).background(Color(color), RoundedCornerShape(4.dp)))

@Composable
private fun EventLine(event: CalEvent, detail: String?, edge: Dp, onOpen: (CalEvent, LayoutCoordinates) -> Unit) {
    var at by remember { mutableStateOf<LayoutCoordinates?>(null) }
    Line(Modifier.onGloballyPositioned { at = it }.clickable { at?.let { onOpen(event, it) } }.heightIn(min = 48.dp).padding(vertical = 4.dp), edge, { Swatch(event.color) }) {
        Column(Modifier.weight(1f)) {
            Text(event.title, style = MaterialTheme.typography.bodyMedium, fontWeight = FontWeight.Medium, maxLines = 1, overflow = TextOverflow.Ellipsis)
            if (detail != null) Text(detail, style = MaterialTheme.typography.bodySmall, color = MaterialTheme.colorScheme.onSurfaceVariant)
        }
    }
}

@Composable
private fun FreeLine(text: String, edge: Dp) {
    val muted = MaterialTheme.colorScheme.onSurfaceVariant
    Line(Modifier.heightIn(min = 36.dp), edge, {
        Canvas(Modifier.size(12.dp)) {
            val width = 1.5.dp.toPx()
            drawCircle(muted, size.minDimension / 2 - width / 2, style = Stroke(width, pathEffect = PathEffect.dashPathEffect(floatArrayOf(2.4.dp.toPx(), 1.45.dp.toPx()))))
        }
    }) { Text(text, style = MaterialTheme.typography.bodyMedium.copy(fontSize = 13.sp), color = muted) }
}
