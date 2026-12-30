package com.vuhpquang.calslide.core

import org.junit.Assert.assertEquals
import org.junit.Test

/** The stored form is the Mac's (`calslide.accent`): a preset's id, `system` or `custom:#RRGGBB`. */
class AccentChoiceTest {
    @Test fun presetsAndSystem() {
        val ids = listOf("teal", "blue", "indigo", "orange", "pink", "graphite")
        assertEquals("ids are a file format", ids, AccentPreset.entries.map { it.raw })
        for (p in AccentPreset.entries) assertEquals(p, AccentChoice.parse(p.raw))
        assertEquals(AccentChoice.System, AccentChoice.parse("system"))
        assertEquals("system", AccentChoice.System.raw)
    }

    @Test fun customColours() {
        assertEquals(AccentChoice.Custom(0x1E90FF), AccentChoice.parse("custom:#1E90FF"))
        assertEquals(AccentChoice.Custom(0x1E90FF), AccentChoice.parse("custom:#1e90ff"))
        assertEquals("custom:#1E90FF", AccentChoice.Custom(0x1E90FF).raw)
        assertEquals("custom:#00000A", AccentChoice.Custom(0x00000A).raw)
    }

    @Test fun anythingElseIsTeal() {
        for (raw in listOf(null, "", "purple", "custom:", "custom:#12345", "custom:#GGGGGG", "custom:1E90FF", "#1E90FF", "custom:#1E90FF00", "custom:#-1E90F"))
            assertEquals("$raw", AccentPreset.Teal, AccentChoice.parse(raw))
    }
}
