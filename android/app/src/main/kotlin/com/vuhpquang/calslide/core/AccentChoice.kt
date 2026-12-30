package com.vuhpquang.calslide.core

/** The accent the owner picked. [raw] is stored, in the Mac's form (`calslide.accent`): never rename. */
sealed interface AccentChoice {
    val raw: String
    val title: String

    /** The accent Android takes from the wallpaper. */
    data object System : AccentChoice {
        override val raw = "system"
        override val title = "System accent color"
    }

    /** [rgb] is 0xRRGGBB, as picked. */
    data class Custom(val rgb: Int) : AccentChoice {
        override val raw get() = CUSTOM + "%06X".format(rgb and 0xFFFFFF)
        override val title get() = "Custom color"
    }

    companion object {
        private const val CUSTOM = "custom:#"
        private val HEX = Regex("[0-9A-Fa-f]{6}")

        /** Anything unreadable is teal. */
        fun parse(raw: String?): AccentChoice = when {
            raw == System.raw -> System
            raw != null && raw.startsWith(CUSTOM) && HEX.matches(raw.drop(CUSTOM.length)) -> Custom(raw.drop(CUSTOM.length).toInt(16))
            else -> AccentPreset.entries.firstOrNull { it.raw == raw } ?: AccentPreset.Teal
        }
    }
}

/** Hand-picked pairs, 0xRRGGBB: the accent in light (white text on it), in dark, and the text on the dark one. */
enum class AccentPreset(override val raw: String, override val title: String, val light: Int, val dark: Int, val onDark: Int) : AccentChoice {
    Teal("teal", "Teal", 0x0F7C74, 0x3CC4B4, 0x06201D),
    Blue("blue", "Blue", 0x1D63C4, 0x5AA2FF, 0x061A33),
    Indigo("indigo", "Indigo", 0x4B45C2, 0x9590FF, 0x110F33),
    Orange("orange", "Orange", 0xB04A0A, 0xFF9A4D, 0x2B1300),
    Pink("pink", "Pink", 0xB82C66, 0xFF7AAE, 0x33061A),
    Graphite("graphite", "Graphite", 0x5B636D, 0xA7AFB9, 0x15181B),
}
