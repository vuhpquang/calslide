package com.vuhpquang.calslide.ui.theme

import androidx.compose.foundation.isSystemInDarkTheme
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.darkColorScheme
import androidx.compose.material3.lightColorScheme
import androidx.compose.runtime.Composable
import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.runtime.remember
import androidx.compose.runtime.staticCompositionLocalOf
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.toArgb
import androidx.compose.ui.res.colorResource
import com.vuhpquang.calslide.core.AccentChoice
import com.vuhpquang.calslide.core.AccentPreset
import com.vuhpquang.calslide.core.Contrast
import com.vuhpquang.calslide.core.HighlightColor
import com.vuhpquang.calslide.data.Appearance

private val HighlightColor.light: Int
    get() = when (this) {
        HighlightColor.Red -> 0xD32F2F
        HighlightColor.Orange -> 0xC25100
        HighlightColor.Yellow -> 0x9A6B00
        HighlightColor.Green -> 0x2E7D32
        HighlightColor.Teal -> 0x00796B
        HighlightColor.Blue -> 0x1976D2
        HighlightColor.Purple -> 0x7B1FA2
        HighlightColor.Pink -> 0xC2185B
        HighlightColor.Gray -> 0x757575
    }

private val HighlightColor.dark: Int
    get() = when (this) {
        HighlightColor.Red -> 0xFF6B6B
        HighlightColor.Orange -> 0xFFA040
        HighlightColor.Yellow -> 0xFFD54F
        HighlightColor.Green -> 0x66BB6A
        HighlightColor.Teal -> 0x4DB6AC
        HighlightColor.Blue -> 0x64B5F6
        HighlightColor.Purple -> 0xBA68C8
        HighlightColor.Pink -> 0xF06292
        HighlightColor.Gray -> 0x9E9E9E
    }

/** CalSlide's colours (DESIGN.md §3 and "Android"), as ARGB so the canvas and Compose share one source. */
class Palette private constructor(
    val dark: Boolean,
    /** Fills and strokes on the canvas: today, the span in view, busy days. */
    val accent: Int,
    val onAccent: Int,
    /** The accent where it is read (buttons, links, values). The same colour, unless a custom one is too faint for text. */
    val accentText: Int,
    val onAccentText: Int,
    val accentSoft: Int,
    val now: Int,
    val canvas: Int,
    val card: Int,
    val menu: Int,
    val dialog: Int,
    /** A snackbar: the other appearance's surface, with text and an accent that read on it. */
    val inverse: Int,
    val onInverse: Int,
    val inverseAccent: Int,
    val text: Int,
    val secondary: Int,
    val tertiary: Int,
    val line: Int,
    /** Days off and off hours, already mixed over the canvas: large fills stay opaque and cheap. */
    val off: Int,
    val todayWash: Int,
    /** Today's background on the open day's card, so opening today keeps it. */
    val todayCard: Int,
    private val eventAlpha: Float,
) {
    fun eventFill(color: Int): Int = mix(color, canvas, eventAlpha)

    /** A highlight's own colour (the Mac's): stripes, dots, the year band. */
    fun highlight(color: HighlightColor): Int = argb(if (dark) color.dark else color.light)

    private val tints = HashMap<Long, Int>()

    /** A highlighted day's ground: [base], whatever the day has, with a breath of the highlight in it. Opaque. */
    fun tint(color: HighlightColor?, base: Int): Int = if (color == null) base else tints.getOrPut((base.toLong() shl 8) or color.ordinal.toLong()) {
        // Fainter where the day's quiet text would stop reading: today's card in the dark is already coloured.
        val strengths = generateSequence(if (dark) 0.16f else 0.1f) { it - 0.01f }.takeWhile { it > 0.03f }
        strengths.map { mix(highlight(color), base, it) }.firstOrNull { Contrast.ratio(secondary, it) >= 4.5 } ?: base
    }

    private val dates = HashMap<HighlightColor?, Int>()

    /** Today's date without its badge: the accent, made to read on every ground today can have under [highlight]'s tint. */
    fun todayText(highlight: HighlightColor?): Int = dates.getOrPut(highlight) {
        listOf(canvas, card, off, todayWash, todayCard, mix(off, todayWash, 0.5f), mix(off, todayCard, 0.5f))
            .fold(accentText) { color, ground -> Contrast.reach(4.5, color, tint(highlight, ground), lighter = dark) }
    }

    /** The ground of a highlight's label. */
    fun pill(color: HighlightColor, base: Int = canvas): Int = mix(highlight(color), base, if (dark) 0.34f else 0.2f)

    companion object {
        fun mix(top: Int, base: Int, alpha: Float): Int {
            fun ch(shift: Int): Int {
                val t = (top shr shift) and 0xFF
                val b = (base shr shift) and 0xFF
                return (b + (t - b) * alpha + 0.5f).toInt().coerceIn(0, 255)
            }
            return (0xFF shl 24) or (ch(16) shl 16) or (ch(8) shl 8) or ch(0)
        }

        private fun argb(rgb: Int) = (0xFF shl 24) or rgb

        /** [system] is Android's own accent for this appearance. A preset is used as it is; the rest are made to read. */
        fun of(dark: Boolean, choice: AccentChoice, system: Int): Palette {
            val canvas = argb(if (dark) 0x1E1E1E else 0xFFFFFF)
            val card = argb(if (dark) 0x272928 else 0xFFFFFF)
            val dialog = argb(if (dark) 0x2E3130 else 0xEFF3F2)
            val accent = when (choice) {
                is AccentPreset -> argb(if (dark) choice.dark else choice.light)
                is AccentChoice.Custom -> Contrast.reach(3.0, argb(choice.rgb), card, lighter = dark)
                AccentChoice.System -> Contrast.reach(3.0, system, card, lighter = dark)
            }
            val accentText = Contrast.reach(4.5, accent, dialog, lighter = dark)
            fun on(color: Int) = if (choice is AccentPreset) argb(if (dark) choice.onDark else 0xFFFFFF) else Contrast.on(color)
            val inverse = argb(if (dark) 0xECEFEE else 0x2E3130)
            val inverseAccent = Contrast.reach(4.5, if (choice is AccentPreset) argb(if (dark) choice.light else choice.dark) else accent, inverse, lighter = !dark)
            val soft = if (choice == AccentPreset.Teal) argb(if (dark) 0x173A36 else 0xDCEFEC) else mix(accent, canvas, if (dark) 0.2f else 0.14f)
            val off = if (dark) mix(argb(0xFFFFFF), canvas, 0.03f) else mix(argb(0x000000), canvas, 0.05f)
            val todayWash = mix(accent, canvas, if (dark) 0.14f else 0.07f)
            val todayCard = mix(accent, card, if (dark) 0.14f else 0.07f)
            // A very light or very dark accent moves today's background: the quiet text keeps up with it.
            val today = listOf(todayWash, todayCard, mix(off, todayWash, 0.5f), mix(off, todayCard, 0.5f))
            fun readable(text: Int) = today.fold(argb(text)) { color, surface -> Contrast.reach(4.5, color, surface, lighter = dark) }
            return Palette(
                dark, accent, onAccent = on(accent), accentText, onAccentText = on(accentText), accentSoft = soft,
                now = argb(if (dark) 0xFF6B6F else 0xE5484D), canvas, card, menu = if (dark) card else argb(0xF4F7F6), dialog,
                inverse, onInverse = argb(if (dark) 0x1B1F1E else 0xECEFEE), inverseAccent,
                text = argb(if (dark) 0xECEFEE else 0x1B1F1E), secondary = readable(if (dark) 0xADB5B2 else 0x57605D),
                tertiary = readable(if (dark) 0x9AA3A0 else 0x656E6B), line = argb(if (dark) 0x353938 else 0xE2E6E5),
                off, todayWash, todayCard, eventAlpha = if (dark) 0.34f else 0.18f,
            )
        }
    }
}

val LocalPalette = staticCompositionLocalOf<Palette> { error("outside CalSlideTheme") }

private fun scheme(p: Palette) = if (p.dark) {
    darkColorScheme(
        primary = Color(p.accentText), onPrimary = Color(p.onAccentText), primaryContainer = Color(p.accentSoft), onPrimaryContainer = Color(p.text),
        secondary = Color(p.accentText), onSecondary = Color(p.onAccentText), secondaryContainer = Color(p.accentSoft), onSecondaryContainer = Color(p.text),
        background = Color(p.canvas), onBackground = Color(p.text), surface = Color(p.canvas), onSurface = Color(p.text),
        onSurfaceVariant = Color(p.secondary), surfaceContainerLowest = Color(p.canvas), surfaceContainerLow = Color(p.card),
        surfaceContainer = Color(p.menu), surfaceContainerHigh = Color(p.dialog), surfaceContainerHighest = Color(0xFF383C3B),
        inverseSurface = Color(p.inverse), inverseOnSurface = Color(p.onInverse), inversePrimary = Color(p.inverseAccent),
        outline = Color(p.tertiary), outlineVariant = Color(p.line), error = Color(0xFFFF8A8D), onError = Color(0xFF3A0A0C),
    )
} else {
    lightColorScheme(
        primary = Color(p.accentText), onPrimary = Color(p.onAccentText), primaryContainer = Color(p.accentSoft), onPrimaryContainer = Color(p.text),
        secondary = Color(p.accentText), onSecondary = Color(p.onAccentText), secondaryContainer = Color(p.accentSoft), onSecondaryContainer = Color(p.text),
        background = Color(p.canvas), onBackground = Color(p.text), surface = Color(p.canvas), onSurface = Color(p.text),
        onSurfaceVariant = Color(p.secondary), surfaceContainerLowest = Color(p.canvas), surfaceContainerLow = Color(p.canvas),
        surfaceContainer = Color(p.menu), surfaceContainerHigh = Color(p.dialog), surfaceContainerHighest = Color(0xFFE6EBEA),
        inverseSurface = Color(p.inverse), inverseOnSurface = Color(p.onInverse), inversePrimary = Color(p.inverseAccent),
        outline = Color(p.tertiary), outlineVariant = Color(p.line),
    )
}

@Composable
fun isDark(appearance: Appearance): Boolean = when (appearance) {
    Appearance.System -> isSystemInDarkTheme()
    Appearance.Light -> false
    Appearance.Dark -> true
}

/** Android's accent, which follows the wallpaper. */
@Composable
fun systemAccent(dark: Boolean): Int = colorResource(if (dark) android.R.color.system_accent1_200 else android.R.color.system_accent1_600).toArgb()

@Composable
fun CalSlideTheme(dark: Boolean, accent: AccentChoice, content: @Composable () -> Unit) {
    val system = systemAccent(dark)
    val palette = remember(dark, accent, system) { Palette.of(dark, accent, system) }
    val colors = remember(palette) { scheme(palette) }
    CompositionLocalProvider(LocalPalette provides palette) {
        MaterialTheme(colorScheme = colors, content = content)
    }
}
