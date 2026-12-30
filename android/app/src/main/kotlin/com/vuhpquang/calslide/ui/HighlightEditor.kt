package com.vuhpquang.calslide.ui

import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.selection.selectableGroup
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.text.KeyboardOptions
import androidx.compose.foundation.verticalScroll
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.outlined.Add
import androidx.compose.material.icons.outlined.CalendarToday
import androidx.compose.material.icons.outlined.Delete
import androidx.compose.material3.Button
import androidx.compose.material3.ButtonDefaults
import androidx.compose.material3.DatePicker
import androidx.compose.material3.DatePickerDialog
import androidx.compose.material3.ExperimentalMaterial3Api
import androidx.compose.material3.Icon
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.ModalBottomSheet
import androidx.compose.material3.OutlinedTextField
import androidx.compose.material3.OutlinedTextFieldDefaults
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.material3.rememberDatePickerState
import androidx.compose.material3.rememberModalBottomSheetState
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.geometry.Rect
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.layout.onSizeChanged
import androidx.compose.ui.platform.LocalConfiguration
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.clearAndSetSemantics
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.heading
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.TextStyle
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.input.ImeAction
import androidx.compose.ui.text.input.KeyboardCapitalization
import androidx.compose.ui.text.rememberTextMeasurer
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import com.vuhpquang.calslide.CalSlideApplication
import com.vuhpquang.calslide.core.Highlight
import com.vuhpquang.calslide.core.HighlightColor
import com.vuhpquang.calslide.core.Highlights
import com.vuhpquang.calslide.data.HighlightBook
import com.vuhpquang.calslide.ui.theme.LocalPalette
import java.time.Instant
import java.time.LocalDate
import java.time.ZoneOffset
import java.time.format.DateTimeFormatter
import java.util.Locale

/** The editor over the days. They stay clear above it: they already wear the colour and the dates being picked. */
@OptIn(ExperimentalMaterial3Api::class)
@Composable
fun HighlightSheet(book: HighlightBook, draft: Highlight) {
    ModalBottomSheet(book::cancel, sheetState = rememberModalBottomSheetState(skipPartiallyExpanded = true), scrimColor = Color.Black.copy(alpha = 0.1f)) {
        var picking by rememberSaveable { mutableStateOf<Boolean?>(null) }
        Editor(book, draft, picking, { picking = it }, Modifier.verticalScroll(rememberScrollState()).padding(horizontal = 20.dp).padding(bottom = 20.dp))
    }
}

/** The same beside the highlight's label ([spot], dp from the top left of whatever this is placed in). */
@Composable
fun HighlightPopover(book: HighlightBook, draft: Highlight, spot: Rect) {
    var picking by rememberSaveable { mutableStateOf<Boolean?>(null) }
    // A touch in the date picker is a touch outside this popover.
    Popover(spot, if (book.isNew) NEW else EDIT, { if (picking == null) book.cancel() }) {
        Editor(book, draft, picking, { picking = it }, Modifier.verticalScroll(rememberScrollState()).padding(20.dp))
    }
}

private const val NEW = "Highlight days"
private const val EDIT = "Edit highlight"

/** [picking]: true while the first day is being picked, false for the last one. */
@Composable
private fun Editor(book: HighlightBook, draft: Highlight, picking: Boolean?, onPicking: (Boolean?) -> Unit, modifier: Modifier) {
    val palette = LocalPalette.current
    var width by remember { mutableIntStateOf(Int.MAX_VALUE) }
    Column(modifier.fillMaxWidth().onSizeChanged { width = it.width }, verticalArrangement = Arrangement.spacedBy(12.dp)) {
        Text(
            if (book.isNew) NEW else EDIT, Modifier.semantics { heading() },
            style = MaterialTheme.typography.titleMedium, fontSize = 18.sp, fontWeight = FontWeight.SemiBold,
        )
        OutlinedTextField(
            draft.label, { book.change(draft.copy(label = it)) }, Modifier.fillMaxWidth(), label = { Text("Label") }, singleLine = true,
            keyboardOptions = KeyboardOptions(capitalization = KeyboardCapitalization.Sentences, imeAction = ImeAction.Done),
        )
        Row(Modifier.fillMaxWidth().selectableGroup()) {
            for (c in HighlightColor.entries) Swatch(c.name, Color(palette.highlight(c)), draft.color == c, Modifier.weight(1f)) { book.change(draft.copy(color = c)) }
        }
        val from = shortDate(draft.start)
        val to = shortDate(draft.end)
        // Side by side while both dates can be read whole, if need be in a smaller size.
        val measurer = rememberTextMeasurer()
        val room = with(LocalDensity.current) { (width - 12.dp.toPx()) / 2 - 68.dp.toPx() } // the field's padding and its icon
        val style = listOf(MaterialTheme.typography.bodyLarge, MaterialTheme.typography.bodyMedium)
            .firstOrNull { style -> listOf(from, to).all { measurer.measure(it, style, maxLines = 1).size.width <= room } }
        val fields = @Composable { m: Modifier ->
            DateField("From", from, style ?: MaterialTheme.typography.bodyLarge, m) { onPicking(true) }
            DateField("To", to, style ?: MaterialTheme.typography.bodyLarge, m) { onPicking(false) }
        }
        if (style == null) fields(Modifier.fillMaxWidth())
        else Row(horizontalArrangement = Arrangement.spacedBy(12.dp)) { fields(Modifier.weight(1f)) }
        Row(Modifier.fillMaxWidth(), Arrangement.spacedBy(8.dp), Alignment.CenterVertically) {
            if (!book.isNew) {
                TextButton(book::delete, colors = ButtonDefaults.textButtonColors(contentColor = MaterialTheme.colorScheme.error)) {
                    Icon(Icons.Outlined.Delete, null, Modifier.padding(end = 8.dp).size(20.dp))
                    Text("Delete")
                }
            }
            Spacer(Modifier.weight(1f))
            TextButton(book::cancel) { Text("Cancel") }
            Button(book::save) { Text("Save") }
        }
    }
    if (picking != null) DayPicker(if (picking) draft.start else draft.end, { onPicking(null) }) {
        book.change(if (picking) draft.startingOn(it) else draft.endingOn(it))
        onPicking(null)
    }
}

/** The weekday helps in the weeks around; further away the year does. */
@Composable
private fun shortDate(date: LocalDate): String =
    DateTimeFormatter.ofPattern(if (date.year == LocalDate.now().year) "EEE d MMM" else "d MMM yyyy", LocalConfiguration.current.locales[0]).format(date)

/** Looks like the label's field, opens Android's calendar. */
@Composable
private fun DateField(label: String, text: String, style: TextStyle, modifier: Modifier, onClick: () -> Unit) {
    val scheme = MaterialTheme.colorScheme
    Box(modifier.clickable(role = Role.Button, onClick = onClick).semantics { contentDescription = "$label, $text" }) {
        OutlinedTextField(
            text, {}, Modifier.fillMaxWidth().clearAndSetSemantics {}, enabled = false, textStyle = style, singleLine = true, label = { Text(label) },
            trailingIcon = { Icon(Icons.Outlined.CalendarToday, null, Modifier.size(20.dp)) },
            colors = OutlinedTextFieldDefaults.colors(
                disabledTextColor = scheme.onSurface, disabledBorderColor = scheme.outline, disabledLabelColor = scheme.onSurfaceVariant,
                disabledTrailingIconColor = scheme.onSurfaceVariant,
            ),
        )
    }
}

@OptIn(ExperimentalMaterial3Api::class)
@Composable
private fun DayPicker(date: LocalDate, onCancel: () -> Unit, onPick: (LocalDate) -> Unit) {
    val state = rememberDatePickerState(date.atStartOfDay(ZoneOffset.UTC).toInstant().toEpochMilli())
    DatePickerDialog(
        onCancel,
        confirmButton = {
            val picked = state.selectedDateMillis
            TextButton({ if (picked != null) onPick(Instant.ofEpochMilli(picked).atZone(ZoneOffset.UTC).toLocalDate()) }, enabled = picked != null) { Text("OK") }
        },
        dismissButton = { TextButton(onCancel) { Text("Cancel") } },
    ) { DatePicker(state, Modifier.verticalScroll(rememberScrollState())) }
}

/** Settings → Highlighted days: all of them, the latest dates first. */
@Composable
fun HighlightsScreen(app: CalSlideApplication, onBack: () -> Unit) {
    val book = app.highlights
    val palette = LocalPalette.current
    val locale = LocalConfiguration.current.locales[0]
    Page("Highlighted days", onBack, actions = { Action("Add", Icons.Outlined.Add) { book.create(LocalDate.now()) } }) {
        val list = Highlights.latestFirst(book.all)
        if (list.isEmpty()) {
            Text("No highlighted days", Modifier.padding(horizontal = 20.dp, vertical = 16.dp), style = MaterialTheme.typography.bodyLarge, color = MaterialTheme.colorScheme.onSurfaceVariant)
        }
        for (h in list) HighlightRow(h, Color(palette.highlight(h.color)), locale) { book.edit(h) }
    }
}

@Composable
private fun HighlightRow(highlight: Highlight, color: Color, locale: Locale, onClick: () -> Unit) {
    Row(
        Modifier.fillMaxWidth().clickable(onClickLabel = "Edit", onClick = onClick).heightIn(min = 64.dp).padding(horizontal = 20.dp, vertical = 8.dp),
        Arrangement.spacedBy(16.dp), Alignment.CenterVertically,
    ) {
        Box(Modifier.size(20.dp).background(color, CircleShape))
        Column(Modifier.weight(1f)) {
            Text(highlight.label.ifEmpty { "No label" }, style = MaterialTheme.typography.bodyLarge, maxLines = 1, overflow = TextOverflow.Ellipsis)
            Text(highlight.dates(locale), style = MaterialTheme.typography.bodyMedium, fontSize = 13.sp, color = MaterialTheme.colorScheme.onSurfaceVariant)
        }
    }
}
