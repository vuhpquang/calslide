package com.vuhpquang.calslide.core

import android.view.KeyEvent
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Test

class ShortcutTest {
    private fun of(key: Int, ctrl: Boolean = false, alt: Boolean = false, shift: Boolean = false) = Shortcut.of(key, ctrl, alt, shift)

    @Test fun everyListedShortcutIsReachable() {
        for (s in Shortcut.entries) assertEquals(s, of(s.key, s.ctrl, s.alt, s.shift))
    }

    @Test fun theMacsVariants() {
        assertEquals(Shortcut.Today, of(KeyEvent.KEYCODE_T, ctrl = true))
        assertEquals(Shortcut.Today, of(KeyEvent.KEYCODE_T, shift = true))
        assertEquals(Shortcut.ZoomIn, of(KeyEvent.KEYCODE_EQUALS, ctrl = true))
        assertEquals(Shortcut.ZoomIn, of(KeyEvent.KEYCODE_EQUALS, shift = true))
        assertEquals(Shortcut.ZoomIn, of(KeyEvent.KEYCODE_NUMPAD_ADD))
        assertEquals(Shortcut.ZoomOut, of(KeyEvent.KEYCODE_MINUS, ctrl = true))
    }

    @Test fun otherKeysStayWithAndroid() {
        assertNull(of(KeyEvent.KEYCODE_TAB))
        assertNull(of(KeyEvent.KEYCODE_DPAD_UP))
        assertNull(of(KeyEvent.KEYCODE_S, ctrl = true))
        assertNull(of(KeyEvent.KEYCODE_DPAD_LEFT, alt = true))
    }
}
