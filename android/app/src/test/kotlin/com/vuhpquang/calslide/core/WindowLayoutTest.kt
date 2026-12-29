package com.vuhpquang.calslide.core

import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test

class WindowLayoutTest {
    @Test fun phonesAndNarrowSplitsKeepThePhoneLayout() {
        assertEquals(WindowLayout.Compact, WindowLayout.of(411.0, 900.0))
        assertEquals(WindowLayout.Compact, WindowLayout.of(599.9, 720.0))
        assertEquals("a tablet's third", WindowLayout.Compact, WindowLayout.of(380.0, 720.0))
        assertEquals("a phone on its side", WindowLayout.Compact, WindowLayout.of(915.0, 411.0))
    }

    @Test fun tabletWidths() {
        assertEquals(WindowLayout.Medium, WindowLayout.of(600.0, 1024.0))
        assertEquals("portrait", WindowLayout.Medium, WindowLayout.of(720.0, 1152.0))
        assertEquals(WindowLayout.Expanded, WindowLayout.of(840.0, 700.0))
        for (w in listOf(1024.0, 1152.0, 1280.0, 1536.0)) assertEquals(WindowLayout.Expanded, WindowLayout.of(w, w / 1.6))
    }

    @Test fun calendarsShowWhereThereIsRoomUntilTheOwnerChooses() {
        assertTrue(WindowLayout.showsSidebar(1024.0, 640.0, null))
        assertFalse("an unfolded phone", WindowLayout.showsSidebar(852.0, 883.0, null))
        assertTrue(WindowLayout.showsSidebar(852.0, 883.0, true))
        assertFalse(WindowLayout.showsSidebar(1536.0, 960.0, false))
        assertFalse("no room, whatever was chosen", WindowLayout.showsSidebar(720.0, 1152.0, true))
    }
}
