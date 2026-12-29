package com.vuhpquang.calslide.ui

import android.content.ActivityNotFoundException
import android.content.Context
import android.content.Intent
import android.net.Uri
import android.text.format.DateFormat
import android.widget.Toast
import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.text.selection.SelectionContainer
import androidx.compose.foundation.verticalScroll
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.automirrored.outlined.Notes
import androidx.compose.material.icons.outlined.Group
import androidx.compose.material.icons.outlined.Link
import androidx.compose.material.icons.outlined.Place
import androidx.compose.material.icons.outlined.Repeat
import androidx.compose.material.icons.outlined.Schedule
import androidx.compose.material.icons.outlined.Videocam
import androidx.compose.material3.ExperimentalMaterial3Api
import androidx.compose.material3.Icon
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.ModalBottomSheet
import androidx.compose.material3.OutlinedButton
import androidx.compose.material3.Text
import androidx.compose.material3.rememberModalBottomSheetState
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.collectAsState
import androidx.compose.runtime.getValue
import androidx.compose.runtime.produceState
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.vector.ImageVector
import androidx.compose.ui.platform.LocalConfiguration
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import com.vuhpquang.calslide.CalSlideApplication
import com.vuhpquang.calslide.core.CalEvent
import com.vuhpquang.calslide.core.EventWhen
import com.vuhpquang.calslide.core.MeetingLink
import com.vuhpquang.calslide.data.EventDetails
import com.vuhpquang.calslide.usage.Feature
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.withContext

/** Everything about one event. Reading only: changes happen in the phone's own calendar app. */
@OptIn(ExperimentalMaterial3Api::class)
@Composable
fun EventSheet(app: CalSlideApplication, event: CalEvent, onDismiss: () -> Unit) {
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
    ModalBottomSheet(onDismiss, sheetState = rememberModalBottomSheetState(skipPartiallyExpanded = true)) {
        Column(Modifier.fillMaxWidth().verticalScroll(rememberScrollState()).padding(horizontal = 24.dp).padding(bottom = 24.dp)) {
            SelectionContainer { Text(event.title, style = MaterialTheme.typography.headlineSmall, fontWeight = FontWeight.SemiBold) }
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
