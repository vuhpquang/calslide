package com.vuhpquang.calslide.ui

import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.ExperimentalLayoutApi
import androidx.compose.foundation.layout.FlowRow
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.widthIn
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.selection.selectable
import androidx.compose.foundation.selection.selectableGroup
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.verticalScroll
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.outlined.Palette
import androidx.compose.material.icons.outlined.Wallpaper
import androidx.compose.material3.AlertDialog
import androidx.compose.material3.ExperimentalMaterial3Api
import androidx.compose.material3.Icon
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Slider
import androidx.compose.material3.SliderState
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableFloatStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.toArgb
import androidx.compose.ui.graphics.vector.ImageVector
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.clearAndSetSemantics
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import com.vuhpquang.calslide.core.AccentChoice
import com.vuhpquang.calslide.core.AccentPreset
import com.vuhpquang.calslide.data.Prefs
import com.vuhpquang.calslide.ui.theme.LocalPalette
import com.vuhpquang.calslide.ui.theme.Palette
import com.vuhpquang.calslide.ui.theme.systemAccent
import java.time.LocalDate

private const val CHOICES = 8

/** The Mac's accents: six presets, the system's, and a colour of one's own. */
@OptIn(ExperimentalLayoutApi::class)
@Composable
fun AccentRow(prefs: Prefs) {
    var picking by rememberSaveable { mutableStateOf(false) }
    val dark = LocalPalette.current.dark
    val system = systemAccent(dark)
    val custom = (prefs.accent as? AccentChoice.Custom) ?: prefs.customAccent
    @Composable fun swatch(choice: AccentChoice) = remember(choice, dark, system) { Palette.of(dark, choice, system) }
    // Circles sit 10 dp inside their 48 dp targets: the row starts that much earlier, so they line up with the labels.
    FlowRow(
        Modifier.fillMaxWidth().heightIn(min = 56.dp).padding(horizontal = 10.dp, vertical = 6.dp),
        horizontalArrangement = Arrangement.SpaceBetween, itemVerticalAlignment = Alignment.CenterVertically,
    ) {
        Text("Accent color", Modifier.padding(start = 10.dp, end = 16.dp), style = MaterialTheme.typography.bodyLarge)
        Row(Modifier.widthIn(max = 48.dp * CHOICES).selectableGroup()) {
            for (p in AccentPreset.entries) Swatch(p.title, Color(swatch(p).accent), prefs.accent == p, Modifier.weight(1f)) { prefs.accent = p }
            val android = swatch(AccentChoice.System)
            Swatch(AccentChoice.System.title, Color(android.accent), prefs.accent == AccentChoice.System, Modifier.weight(1f), Icons.Outlined.Wallpaper, Color(android.onAccent)) {
                prefs.accent = AccentChoice.System
            }
            val own = custom?.let { swatch(it) }
            Swatch(
                "Custom color", own?.let { Color(it.accent) }, prefs.accent is AccentChoice.Custom, Modifier.weight(1f), Icons.Outlined.Palette,
                own?.let { Color(it.onAccent) } ?: MaterialTheme.colorScheme.onSurfaceVariant,
            ) { picking = true }
        }
    }
    if (picking) {
        ColorDialog(custom?.rgb ?: (LocalPalette.current.accent and 0xFFFFFF), onCancel = { picking = false }) {
            prefs.customAccent = AccentChoice.Custom(it)
            prefs.accent = AccentChoice.Custom(it)
            picking = false
        }
    }
}

/** One colour to pick; [fill] is null for a custom one nobody has chosen yet. The one in use wears a ring. */
@Composable
internal fun Swatch(
    title: String, fill: Color?, selected: Boolean, modifier: Modifier, icon: ImageVector? = null, iconTint: Color = Color.Unspecified, onPick: () -> Unit,
) {
    Box(modifier) {
        Tip(title) {
            Box(
                Modifier.fillMaxWidth().height(48.dp).clip(RoundedCornerShape(12.dp))
                    .selectable(selected, role = Role.RadioButton, onClick = onPick).semantics { contentDescription = title },
                contentAlignment = Alignment.Center,
            ) {
                if (selected && fill != null) Box(Modifier.size(36.dp).border(2.dp, fill, CircleShape))
                Box(
                    Modifier.size(28.dp).then(if (fill != null) Modifier.background(fill, CircleShape) else Modifier.border(1.dp, MaterialTheme.colorScheme.outline, CircleShape)),
                    contentAlignment = Alignment.Center,
                ) {
                    if (icon != null) Icon(icon, null, Modifier.size(16.dp), tint = iconTint)
                }
            }
        }
    }
}

/** Android has no colour picker of its own: three sliders, and today's date as it will look in light and in dark. */
@Composable
private fun ColorDialog(start: Int, onCancel: () -> Unit, onSave: (Int) -> Unit) {
    val hsv = remember { FloatArray(3).also { android.graphics.Color.colorToHSV(start, it) } }
    var hue by rememberSaveable { mutableFloatStateOf(hsv[0]) }
    var saturation by rememberSaveable { mutableFloatStateOf(hsv[1]) }
    var brightness by rememberSaveable { mutableFloatStateOf(hsv[2]) }
    val rgb = Color.hsv(hue, saturation, brightness).toArgb() and 0xFFFFFF
    AlertDialog(
        onDismissRequest = onCancel,
        title = { Text("Custom color") },
        text = {
            Column(Modifier.verticalScroll(rememberScrollState())) {
                Row(Modifier.fillMaxWidth().height(64.dp).clip(RoundedCornerShape(12.dp)).clearAndSetSemantics {}) {
                    for (dark in listOf(false, true)) TodayBadge(Palette.of(dark, AccentChoice.Custom(rgb), 0), Modifier.weight(1f))
                }
                Channel("Hue", hue, 0f..360f, (0..360 step 60).map { Color.hsv(it.toFloat(), 1f, 1f) }) { hue = it }
                Channel("Saturation", saturation, 0f..1f, listOf(Color.hsv(hue, 0f, brightness), Color.hsv(hue, 1f, brightness))) { saturation = it }
                Channel("Brightness", brightness, 0f..1f, listOf(Color.Black, Color.hsv(hue, saturation, 1f))) { brightness = it }
            }
        },
        dismissButton = { TextButton(onCancel) { Text("Cancel") } },
        confirmButton = { TextButton({ onSave(rgb) }) { Text("Save") } },
    )
}

@Composable
private fun TodayBadge(palette: Palette, modifier: Modifier) {
    Box(modifier.fillMaxSize().background(Color(palette.todayWash)), contentAlignment = Alignment.Center) {
        Text(
            LocalDate.now().dayOfMonth.toString(),
            Modifier.background(Color(palette.accent), RoundedCornerShape(8.dp)).padding(horizontal = 8.dp, vertical = 2.dp),
            color = Color(palette.onAccent), style = MaterialTheme.typography.titleLarge, fontWeight = FontWeight.SemiBold,
        )
    }
}

@OptIn(ExperimentalMaterial3Api::class)
@Composable
private fun Channel(label: String, value: Float, range: ClosedFloatingPointRange<Float>, colors: List<Color>, onChange: (Float) -> Unit) {
    val state = remember { SliderState(value, trackRange = range) }
    Text(label, Modifier.padding(top = 16.dp), style = MaterialTheme.typography.bodyMedium)
    Slider(
        state, { state.value = it; onChange(it) }, Modifier.semantics { contentDescription = label },
        track = { Box(Modifier.fillMaxWidth().height(16.dp).background(Brush.horizontalGradient(colors), CircleShape)) },
    )
}
