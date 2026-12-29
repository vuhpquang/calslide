package com.vuhpquang.calslide.ui

import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.selection.toggleable
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.Checkbox
import androidx.compose.material3.ExperimentalMaterial3Api
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.ModalBottomSheet
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.runtime.Composable
import androidx.compose.runtime.collectAsState
import androidx.compose.runtime.getValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import com.vuhpquang.calslide.CalSlideApplication
import com.vuhpquang.calslide.usage.Feature

/** Which calendars show, grouped by account. */
@OptIn(ExperimentalMaterial3Api::class)
@Composable
fun CalendarsSheet(app: CalSlideApplication, onDismiss: () -> Unit) {
    val data by app.store.data.collectAsState()
    fun show(ids: List<Long>, shown: Boolean) {
        app.store.setShown(ids, shown)
        app.usage.opened(Feature.CalendarFilter)
    }
    ModalBottomSheet(onDismiss) {
        LazyColumn(Modifier.fillMaxWidth()) {
            for ((account, calendars) in data.calendars.groupBy { it.account }) {
                val anyShown = calendars.any { it.id in data.shown }
                item(key = "account:$account") {
                    Row(Modifier.fillMaxWidth().padding(start = 24.dp, end = 12.dp, top = 8.dp), verticalAlignment = Alignment.CenterVertically) {
                        Text(
                            account, Modifier.weight(1f), style = MaterialTheme.typography.titleSmall, fontWeight = FontWeight.SemiBold,
                            color = MaterialTheme.colorScheme.onSurfaceVariant, maxLines = 1, overflow = TextOverflow.Ellipsis,
                        )
                        TextButton({ show(calendars.map { it.id }, !anyShown) }) { Text(if (anyShown) "Hide all" else "Show all") }
                    }
                }
                items(calendars, key = { it.id }) { c ->
                    val shown = c.id in data.shown
                    Row(
                        Modifier.fillMaxWidth().toggleable(shown, role = Role.Checkbox) { show(listOf(c.id), it) }
                            .heightIn(min = 52.dp).padding(start = 12.dp, end = 24.dp),
                        verticalAlignment = Alignment.CenterVertically,
                    ) {
                        Checkbox(shown, onCheckedChange = null, Modifier.padding(12.dp))
                        Box(Modifier.size(12.dp).background(Color(c.color), RoundedCornerShape(4.dp)))
                        Text(c.title, Modifier.padding(start = 12.dp), style = MaterialTheme.typography.bodyLarge, maxLines = 1, overflow = TextOverflow.Ellipsis)
                    }
                }
            }
            item { Box(Modifier.heightIn(min = 16.dp)) }
        }
    }
}
