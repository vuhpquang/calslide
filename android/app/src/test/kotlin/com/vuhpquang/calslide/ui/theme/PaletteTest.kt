package com.vuhpquang.calslide.ui.theme

import com.vuhpquang.calslide.core.AccentChoice
import com.vuhpquang.calslide.core.AccentPreset
import com.vuhpquang.calslide.core.Contrast
import com.vuhpquang.calslide.core.HighlightColor
import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Test

class PaletteTest {
    private val customs = listOf(0xFFF2A0, 0x0A1F44, 0x1E90FF, 0x000000, 0xFFFFFF, 0x808080, 0xFFFF00, 0x00FF00).map { AccentChoice.Custom(it) }
    private val all: List<AccentChoice> = AccentPreset.entries + AccentChoice.System + customs
    /** What Android may hand out for the wallpaper's accent. */
    private val system = argb(0x4C662B)

    private fun argb(rgb: Int) = 0xFF000000.toInt() or rgb
    private fun palette(choice: AccentChoice, dark: Boolean) = Palette.of(dark, choice, system)
    private fun each(choices: List<AccentChoice> = all, check: (String, Palette) -> Unit) {
        for (c in choices) for (dark in listOf(false, true)) check("$c ${if (dark) "dark" else "light"}", palette(c, dark))
    }
    private fun atLeast(ratio: Double, name: String, top: Int, base: Int) =
        assertTrue("$name: ${Contrast.ratio(top, base)} < $ratio", Contrast.ratio(top, base) >= ratio)

    /** The colours the app had before there was a choice. */
    @Test fun tealIsUnchanged() {
        val light = palette(AccentPreset.Teal, false)
        assertEquals(listOf(0x0F7C74, 0xFFFFFF, 0xDCEFEC, 0x0F7C74).map(::argb), listOf(light.accent, light.onAccent, light.accentSoft, light.accentText))
        assertEquals(argb(0xEEF6F5), light.todayWash)
        val dark = palette(AccentPreset.Teal, true)
        assertEquals(listOf(0x3CC4B4, 0x06201D, 0x173A36, 0x3CC4B4).map(::argb), listOf(dark.accent, dark.onAccent, dark.accentSoft, dark.accentText))
    }

    @Test fun theAccentShowsOnEverySurface() = each { name, p ->
        atLeast(3.0, "$name on the canvas", p.accent, p.canvas)
        atLeast(3.0, "$name on the open day", p.accent, p.card)
    }

    @Test fun theDateReadsOnItsBadge() = each { name, p ->
        atLeast(4.5, "$name badge", p.onAccent, p.accent)
        atLeast(4.5, "$name button", p.onAccentText, p.accentText)
    }

    @Test fun theAccentAsTextReads() = each { name, p ->
        for ((where, surface) in listOf("canvas" to p.canvas, "card" to p.card, "menu" to p.menu, "dialog" to p.dialog)) atLeast(4.5, "$name on the $where", p.accentText, surface)
    }

    @Test fun textReadsOnTodayInEveryAccent() = each { name, p ->
        val surfaces = listOf(p.canvas, p.card, p.off, p.todayWash, p.todayCard, Palette.mix(p.off, p.todayWash, 0.5f), Palette.mix(p.off, p.todayCard, 0.5f))
        for (s in surfaces) for ((role, text) in listOf("text" to p.text, "secondary" to p.secondary, "tertiary" to p.tertiary)) atLeast(4.5, "$name $role", text, s)
        atLeast(4.5, "$name selected", p.text, p.accentSoft)
        atLeast(3.0, "$name selected icon", p.accentText, p.accentSoft)
    }

    /** A highlighted day keeps its ground (a day off, today, the open card) under the tint: everything on it still reads. */
    @Test fun textReadsOnHighlightedDays() = each { name, p ->
        for (c in HighlightColor.entries) {
            val grounds = listOf(p.canvas, p.card, p.off, p.todayWash, p.todayCard, Palette.mix(p.off, p.todayWash, 0.5f), Palette.mix(p.off, p.todayCard, 0.5f))
            for (g in grounds.map { p.tint(c, it) }) {
                atLeast(4.5, "$name $c text", p.text, g)
                atLeast(4.5, "$name $c secondary", p.secondary, g)
            }
            atLeast(4.5, "$name $c label", p.text, p.pill(c))
            atLeast(3.0, "$name $c dot", p.highlight(c), p.canvas)
        }
    }

    /** Without its badge today's date is written in the accent, on whatever ground today has. */
    @Test fun todaysDateReadsWithoutItsBadge() = each { name, p ->
        val grounds = listOf(p.canvas, p.card, p.off, p.todayWash, p.todayCard, Palette.mix(p.off, p.todayWash, 0.5f), Palette.mix(p.off, p.todayCard, 0.5f))
        for (c in HighlightColor.entries + null) for (g in grounds) atLeast(4.5, "$name date, highlight $c", p.todayText(c), p.tint(c, g))
    }

    /** Whatever the owner picks: every hue, pale to vivid, dark to bright. */
    @Test fun theSnackbarsButtonReads() = each { name, p ->
        atLeast(4.5, "$name: undo on a snackbar", p.inverseAccent, p.inverse)
        atLeast(4.5, "$name: text on a snackbar", p.onInverse, p.inverse)
    }

    @Test fun anyCustomColourStaysReadable() {
        val picks = buildList {
            for (r in 0..255 step 51) for (g in 0..255 step 51) for (b in 0..255 step 51) add(AccentChoice.Custom((r shl 16) or (g shl 8) or b))
        }
        each(picks) { name, p ->
            atLeast(3.0, name, p.accent, p.canvas)
            atLeast(3.0, name, p.accent, p.card)
            atLeast(4.5, name, p.onAccent, p.accent)
            atLeast(4.5, name, p.accentText, p.dialog)
            atLeast(4.5, name, p.onAccentText, p.accentText)
            atLeast(4.5, "$name secondary", p.secondary, p.todayCard)
            atLeast(4.5, "$name tertiary", p.tertiary, p.todayCard)
            atLeast(4.5, "$name date", p.todayText(null), p.todayCard)
        }
    }

    @Test fun aCustomColourIsKeptWhereItReads() {
        assertEquals(argb(0x0A1F44), palette(AccentChoice.Custom(0x0A1F44), false).accent)
        assertEquals(argb(0x1E90FF), palette(AccentChoice.Custom(0x1E90FF), true).accent)
        assertTrue("navy is raised in the dark", palette(AccentChoice.Custom(0x0A1F44), true).accent != argb(0x0A1F44))
        assertTrue("pale yellow is darkened in the light", palette(AccentChoice.Custom(0xFFF2A0), false).accent != argb(0xFFF2A0))
    }

    @Test fun systemTakesAndroidsAccent() = assertEquals(system, palette(AccentChoice.System, false).accent)
}
