package com.vuhpquang.calslide.ui.theme

import androidx.compose.foundation.isSystemInDarkTheme
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.darkColorScheme
import androidx.compose.material3.lightColorScheme
import androidx.compose.runtime.Composable
import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.runtime.staticCompositionLocalOf
import androidx.compose.ui.graphics.Color
import com.vuhpquang.calslide.data.Appearance

/** CalSlide's colours (DESIGN.md §3 and "Android"), as ARGB so the canvas and Compose share one source. */
class Palette(
    val dark: Boolean,
    val accent: Int,
    val onAccent: Int,
    val accentSoft: Int,
    val now: Int,
    val canvas: Int,
    val card: Int,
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

    companion object {
        fun mix(top: Int, base: Int, alpha: Float): Int {
            fun ch(shift: Int): Int {
                val t = (top shr shift) and 0xFF
                val b = (base shr shift) and 0xFF
                return (b + (t - b) * alpha + 0.5f).toInt().coerceIn(0, 255)
            }
            return (0xFF shl 24) or (ch(16) shl 16) or (ch(8) shl 8) or ch(0)
        }

        private fun argb(hex: Long) = (0xFF000000 or hex).toInt()

        val Light = argb(0xFFFFFF).let { canvas ->
            Palette(
                dark = false, accent = argb(0x0F7C74), onAccent = canvas, accentSoft = argb(0xDCEFEC), now = argb(0xE5484D),
                canvas = canvas, card = canvas, text = argb(0x1B1F1E), secondary = argb(0x57605D), tertiary = argb(0x656E6B),
                line = argb(0xE2E6E5), off = mix(argb(0x000000), canvas, 0.05f), todayWash = mix(argb(0x0F7C74), canvas, 0.07f), todayCard = mix(argb(0x0F7C74), canvas, 0.07f),
                eventAlpha = 0.18f,
            )
        }
        val Dark = argb(0x1E1E1E).let { canvas ->
            Palette(
                dark = true, accent = argb(0x3CC4B4), onAccent = argb(0x06201D), accentSoft = argb(0x173A36), now = argb(0xFF6B6F),
                canvas = canvas, card = argb(0x272928), text = argb(0xECEFEE), secondary = argb(0xADB5B2), tertiary = argb(0x9AA3A0),
                line = argb(0x353938), off = mix(argb(0xFFFFFF), canvas, 0.03f), todayWash = mix(argb(0x3CC4B4), canvas, 0.14f), todayCard = mix(argb(0x3CC4B4), argb(0x272928), 0.14f),
                eventAlpha = 0.34f,
            )
        }
    }
}

val LocalPalette = staticCompositionLocalOf { Palette.Light }

private fun scheme(p: Palette) = if (p.dark) {
    darkColorScheme(
        primary = Color(p.accent), onPrimary = Color(p.onAccent), primaryContainer = Color(p.accentSoft), onPrimaryContainer = Color(p.text),
        secondary = Color(p.accent), onSecondary = Color(p.onAccent), secondaryContainer = Color(p.accentSoft), onSecondaryContainer = Color(p.text),
        background = Color(p.canvas), onBackground = Color(p.text), surface = Color(p.canvas), onSurface = Color(p.text),
        onSurfaceVariant = Color(p.secondary), surfaceContainerLowest = Color(p.canvas), surfaceContainerLow = Color(p.card),
        surfaceContainer = Color(p.card), surfaceContainerHigh = Color(0xFF2E3130), surfaceContainerHighest = Color(0xFF383C3B),
        outline = Color(p.tertiary), outlineVariant = Color(p.line),
    )
} else {
    lightColorScheme(
        primary = Color(p.accent), onPrimary = Color(p.onAccent), primaryContainer = Color(p.accentSoft), onPrimaryContainer = Color(p.text),
        secondary = Color(p.accent), onSecondary = Color(p.onAccent), secondaryContainer = Color(p.accentSoft), onSecondaryContainer = Color(p.text),
        background = Color(p.canvas), onBackground = Color(p.text), surface = Color(p.canvas), onSurface = Color(p.text),
        onSurfaceVariant = Color(p.secondary), surfaceContainerLowest = Color(p.canvas), surfaceContainerLow = Color(p.canvas),
        surfaceContainer = Color(0xFFF4F7F6), surfaceContainerHigh = Color(0xFFEDF1F0), surfaceContainerHighest = Color(0xFFE6EBEA),
        outline = Color(p.tertiary), outlineVariant = Color(p.line),
    )
}

@Composable
fun isDark(appearance: Appearance): Boolean = when (appearance) {
    Appearance.System -> isSystemInDarkTheme()
    Appearance.Light -> false
    Appearance.Dark -> true
}

@Composable
fun CalSlideTheme(dark: Boolean, content: @Composable () -> Unit) {
    val palette = if (dark) Palette.Dark else Palette.Light
    CompositionLocalProvider(LocalPalette provides palette) {
        MaterialTheme(colorScheme = scheme(palette), content = content)
    }
}
