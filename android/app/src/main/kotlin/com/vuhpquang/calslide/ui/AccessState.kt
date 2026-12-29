package com.vuhpquang.calslide.ui

import android.Manifest
import android.content.Intent
import android.net.Uri
import android.provider.Settings
import androidx.activity.compose.LocalActivity
import androidx.activity.compose.rememberLauncherForActivityResult
import androidx.activity.result.contract.ActivityResultContracts
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.widthIn
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.verticalScroll
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.outlined.CalendarMonth
import androidx.compose.material.icons.outlined.EventBusy
import androidx.compose.material3.Button
import androidx.compose.material3.Icon
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.vector.ImageVector
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import com.vuhpquang.calslide.data.Prefs

/** Before access is given, and after it was refused. Android stops asking after a refusal, so that one leads to its settings. */
@Composable
fun AccessState(prefs: Prefs, onChanged: () -> Unit) {
    val activity = LocalActivity.current
    val context = LocalContext.current
    fun canAskAgain() = activity?.shouldShowRequestPermissionRationale(Manifest.permission.READ_CALENDAR) == true
    var refused by remember { mutableStateOf(prefs.askedForAccess) }
    var mayAsk by remember { mutableStateOf(canAskAgain()) }
    val ask = rememberLauncherForActivityResult(ActivityResultContracts.RequestPermission()) { ok ->
        prefs.askedForAccess = true
        refused = !ok
        mayAsk = canAskAgain()
        onChanged()
    }
    if (!refused) {
        Message(
            Icons.Outlined.CalendarMonth, "See all your calendars in one strip",
            "CalSlide reads the calendars on this phone and never changes them.", "Allow access",
        ) { ask.launch(Manifest.permission.READ_CALENDAR) }
    } else {
        Message(
            Icons.Outlined.EventBusy, "CalSlide can't see your calendars",
            if (mayAsk) "It needs calendar access to show anything." else "Turn on Calendar under Permissions in Android's settings for CalSlide.",
            if (mayAsk) "Allow access" else "Open settings",
        ) {
            if (mayAsk) ask.launch(Manifest.permission.READ_CALENDAR)
            else context.startActivity(Intent(Settings.ACTION_APPLICATION_DETAILS_SETTINGS, Uri.parse("package:${context.packageName}")))
        }
    }
}

@Composable
fun NoCalendars() {
    val context = LocalContext.current
    Message(
        Icons.Outlined.CalendarMonth, "No calendars yet",
        "Add a Google, Exchange or other account with a calendar and it shows up here.", "Open account settings",
    ) { context.startActivity(Intent(Settings.ACTION_SYNC_SETTINGS)) }
}

@Composable
private fun Message(icon: ImageVector, title: String, text: String, button: String, onClick: () -> Unit) {
    Box(Modifier.fillMaxSize().verticalScroll(rememberScrollState()).padding(24.dp), contentAlignment = Alignment.Center) {
        Column(Modifier.widthIn(max = 420.dp).heightIn(min = 320.dp), verticalArrangement = Arrangement.spacedBy(12.dp, Alignment.CenterVertically)) {
            Icon(icon, null, Modifier.size(32.dp), tint = MaterialTheme.colorScheme.primary)
            Text(title, style = MaterialTheme.typography.headlineSmall, fontWeight = FontWeight.SemiBold)
            Text(text, style = MaterialTheme.typography.bodyLarge, color = MaterialTheme.colorScheme.onSurfaceVariant)
            Button(onClick, Modifier.padding(top = 8.dp).heightIn(min = 48.dp)) { Text(button) }
        }
    }
}
