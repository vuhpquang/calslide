package com.vuhpquang.calslide.ui

import android.content.ActivityNotFoundException
import android.content.Context
import android.content.Intent
import android.net.Uri
import android.text.format.DateFormat
import android.widget.Toast
import androidx.compose.foundation.BorderStroke
import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.WindowInsets
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.safeDrawing
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.text.selection.SelectionContainer
import androidx.compose.foundation.verticalScroll
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.automirrored.outlined.Notes
import androidx.compose.material.icons.outlined.Close
import androidx.compose.material.icons.outlined.Group
import androidx.compose.material.icons.outlined.Link
import androidx.compose.material.icons.outlined.Place
import androidx.compose.material.icons.outlined.Repeat
import androidx.compose.material.icons.outlined.Schedule
import androidx.compose.material.icons.outlined.Videocam
import androidx.compose.material3.ExperimentalMaterial3Api
import androidx.compose.material3.Icon
import androidx.compose.material3.IconButton
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.ModalBottomSheet
import androidx.compose.material3.OutlinedButton
import androidx.compose.material3.Surface
import androidx.compose.material3.Text
import androidx.compose.material3.rememberModalBottomSheetState
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.collectAsState
import androidx.compose.runtime.getValue
import androidx.compose.runtime.produceState
import androidx.compose.runtime.remember
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.geometry.Rect
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.vector.ImageVector
import androidx.compose.ui.platform.LocalConfiguration
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.semantics.paneTitle
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.IntOffset
import androidx.compose.ui.unit.IntRect
import androidx.compose.ui.unit.IntSize
import androidx.compose.ui.unit.LayoutDirection
import androidx.compose.ui.unit.dp
import androidx.compose.ui.window.Popup
import androidx.compose.ui.window.PopupPositionProvider
import androidx.compose.ui.window.PopupProperties
import com.vuhpquang.calslide.CalSlideApplication
import com.vuhpquang.calslide.core.CalEvent
import com.vuhpquang.calslide.core.EventWhen
import com.vuhpquang.calslide.core.MeetingLink
import com.vuhpquang.calslide.data.EventDetails
import com.vuhpquang.calslide.usage.Feature
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.withContext

/** An event's details on a phone. */
@OptIn(ExperimentalMaterial3Api::class)
@Composable
fun EventSheet(app: CalSlideApplication, event: CalEvent, onDismiss: () -> Unit) {
    ModalBottomSheet(onDismiss, sheetState = rememberModalBottomSheetState(skipPartiallyExpanded = true)) {
        Box(Modifier.verticalScroll(rememberScrollState())) { EventDetails(app, event, Modifier.padding(horizontal = 24.dp).padding(bottom = 24.dp)) }
    }
}

/** An event's details beside its day and level with it. */
@Composable
fun EventPopover(app: CalSlideApplication, event: CalEvent, spot: Rect, onDismiss: () -> Unit) = Popover(spot, event.title, onDismiss) {
    Box {
        Box(Modifier.verticalScroll(rememberScrollState())) {
            EventDetails(app, event, Modifier.padding(start = 20.dp, end = 20.dp, top = 18.dp, bottom = 16.dp), titleEnd = 32.dp)
        }
        IconButton(onDismiss, Modifier.align(Alignment.TopEnd).padding(4.dp)) { Icon(Icons.Outlined.Close, "Close") }
    }
}

/**
 * The Mac's popover: beside [spot] and level with it, or under it (else over it) where neither side has room, so
 * what it is about stays in sight. [spot] is in dp from the top left of whatever this is placed in.
 */
@Composable
internal fun Popover(spot: Rect, title: String, onDismiss: () -> Unit, content: @Composable () -> Unit) {
    val density = LocalDensity.current
    val insets = WindowInsets.safeDrawing
    val position = remember(spot, density, insets) {
        object : PopupPositionProvider {
            override fun calculatePosition(anchorBounds: IntRect, windowSize: IntSize, layoutDirection: LayoutDirection, popupContentSize: IntSize): IntOffset =
                with(density) {
                    val gap = 8.dp.roundToPx()
                    val left = anchorBounds.left + spot.left.dp.roundToPx()
                    val right = anchorBounds.left + spot.right.dp.roundToPx()
                    val top = anchorBounds.top + spot.top.dp.roundToPx()
                    val bottom = anchorBounds.top + spot.bottom.dp.roundToPx()
                    val firstX = insets.getLeft(this, layoutDirection) + gap
                    val firstY = insets.getTop(this) + gap
                    val lastX = (windowSize.width - insets.getRight(this, layoutDirection) - gap - popupContentSize.width).coerceAtLeast(firstX)
                    val lastY = (windowSize.height - insets.getBottom(this) - gap - popupContentSize.height).coerceAtLeast(firstY)
                    val level = (top - 12.dp.roundToPx()).coerceIn(firstY, lastY)
                    val over = top - gap - popupContentSize.height
                    when {
                        right + gap <= lastX -> IntOffset(right + gap, level)
                        left - gap - popupContentSize.width >= firstX -> IntOffset(left - gap - popupContentSize.width, level)
                        bottom + gap <= lastY || over < firstY -> IntOffset(left.coerceIn(firstX, lastX), (bottom + gap).coerceAtMost(lastY))
                        else -> IntOffset(left.coerceIn(firstX, lastX), over)
                    }
                }
        }
    }
    Popup(position, onDismiss, PopupProperties(focusable = true)) {
        Surface(
            Modifier.width(360.dp).heightIn(max = 560.dp).semantics { paneTitle = title },
            shape = MaterialTheme.shapes.large, color = MaterialTheme.colorScheme.surfaceContainerLow, shadowElevation = 8.dp,
            border = BorderStroke(1.dp, MaterialTheme.colorScheme.outlineVariant),
            content = content,
        )
    }
}

/** Everything about one event. Reading only: changes happen in the device's own calendar app. */
@Composable
private fun EventDetails(app: CalSlideApplication, event: CalEvent, modifier: Modifier, titleEnd: Dp = 0.dp) {
    val context = LocalContext.current
    val data by app.store.data.collectAsState()
    val details by produceState(EventDetails(null, emptyList(), null), event.id) {
        value = withContext(Dispatchers.IO) { runCatching { app.provider.details(event) }.getOrDefault(value) }
    }
    LaunchedEffect(event.id) { app.usage.opened(Feature.EventDetails) }
    val calendar = data.calendars.firstOrNull { it.id == event.calendarId }
    val locale = LocalConfiguration.current.locales[0]
    val notes = MeetingLink.plainNotes(details.notes)
    val link = MeetingLink.find(event.location, notes)
    Column(modifier.fillMaxWidth()) {
        SelectionContainer(Modifier.padding(end = titleEnd)) {
            Text(event.title, style = if (titleEnd > 0.dp) MaterialTheme.typography.titleLarge else MaterialTheme.typography.headlineSmall, fontWeight = FontWeight.SemiBold)
        }
        if (calendar != null) {
            Row(Modifier.padding(top = 6.dp, bottom = 10.dp), verticalAlignment = Alignment.CenterVertically) {
                Box(Modifier.size(12.dp).background(Color(event.color), RoundedCornerShape(4.dp)))
                Text(calendar.title, Modifier.padding(start = 8.dp), style = MaterialTheme.typography.bodyMedium, color = MaterialTheme.colorScheme.onSurfaceVariant)
            }
        }
        Fact(Icons.Outlined.Schedule, EventWhen.describe(event, data.indexer, locale, DateFormat.is24HourFormat(context)))
        details.repeats?.let { Fact(Icons.Outlined.Repeat, it) }
        event.location?.takeIf { it != link }?.let { place ->
            Fact(Icons.Outlined.Place, place) { context.open(Intent(Intent.ACTION_VIEW, Uri.parse("geo:0,0?q=${Uri.encode(place)}")), "No maps app to show this place.") }
        }
        link?.let { url ->
            Fact(if (MeetingLink.isMeeting(url)) Icons.Outlined.Videocam else Icons.Outlined.Link, MeetingLink.host(url) ?: url, accent = true) {
                context.open(Intent(Intent.ACTION_VIEW, Uri.parse(url)), "No app can open this link.")
            }
        }
        if (details.people.isNotEmpty()) {
            Fact(Icons.Outlined.Group, details.people.take(12).joinToString(", ") + if (details.people.size > 12) " +${details.people.size - 12}" else "")
        }
        notes?.let { Fact(Icons.AutoMirrored.Outlined.Notes, it) }
        OutlinedButton(
            { context.open(app.provider.openIntent(event), "No calendar app to open this event.") },
            Modifier.padding(top = 16.dp).fillMaxWidth().heightIn(min = 48.dp),
        ) { Text("Open in Calendar") }
    }
}

@Composable
private fun Fact(icon: ImageVector, text: String, accent: Boolean = false, onClick: (() -> Unit)? = null) {
    Row(
        Modifier.fillMaxWidth().then(if (onClick != null) Modifier.clickable(onClick = onClick) else Modifier).heightIn(min = 48.dp).padding(vertical = 12.dp),
        horizontalArrangement = Arrangement.spacedBy(16.dp),
    ) {
        Icon(icon, null, Modifier.size(24.dp), tint = MaterialTheme.colorScheme.onSurfaceVariant)
        val color = if (accent) MaterialTheme.colorScheme.primary else MaterialTheme.colorScheme.onSurface
        if (onClick != null) Text(text, style = MaterialTheme.typography.bodyLarge, color = color)
        else SelectionContainer { Text(text, style = MaterialTheme.typography.bodyLarge, color = color) }
    }
}

private fun Context.open(intent: Intent, missing: String) {
    try {
        startActivity(intent)
    } catch (e: ActivityNotFoundException) {
        Toast.makeText(this, missing, Toast.LENGTH_SHORT).show()
    }
}
