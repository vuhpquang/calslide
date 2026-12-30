package com.vuhpquang.calslide.core

import android.view.KeyEvent

/** The Mac's keys (⌘ is Ctrl here, ⌥ is Alt). [label], [key] and the modifiers also fill Android's own shortcut list. */
enum class Shortcut(val label: String, val key: Int, val ctrl: Boolean = false, val alt: Boolean = false, val shift: Boolean = false) {
    Earlier("Earlier days", KeyEvent.KEYCODE_DPAD_LEFT),
    Later("Later days", KeyEvent.KEYCODE_DPAD_RIGHT),
    PreviousDay("Open previous day", KeyEvent.KEYCODE_DPAD_LEFT, shift = true),
    NextDay("Open next day", KeyEvent.KEYCODE_DPAD_RIGHT, shift = true),
    PreviousWeek("Open same day a week before", KeyEvent.KEYCODE_DPAD_UP, shift = true),
    NextWeek("Open same day a week after", KeyEvent.KEYCODE_DPAD_DOWN, shift = true),
    Today("Today", KeyEvent.KEYCODE_T),
    ZoomIn("Zoom in", KeyEvent.KEYCODE_PLUS),
    ZoomOut("Zoom out", KeyEvent.KEYCODE_MINUS),
    Days("Days", KeyEvent.KEYCODE_1, ctrl = true),
    Hours("Hours", KeyEvent.KEYCODE_2, ctrl = true),
    Month("Month", KeyEvent.KEYCODE_3, ctrl = true),
    TimeSlots("Time slots", KeyEvent.KEYCODE_T, ctrl = true, shift = true),
    DaySummary("Day summary", KeyEvent.KEYCODE_SPACE),
    Highlight("Highlight day", KeyEvent.KEYCODE_H, ctrl = true, alt = true),
    Calendars("Calendars", KeyEvent.KEYCODE_S, ctrl = true, alt = true),
    EarlierStart("Earlier first hour", KeyEvent.KEYCODE_DPAD_UP, alt = true),
    LaterStart("Later first hour", KeyEvent.KEYCODE_DPAD_DOWN, alt = true),
    EarlierEnd("Earlier last hour", KeyEvent.KEYCODE_DPAD_UP, alt = true, shift = true),
    LaterEnd("Later last hour", KeyEvent.KEYCODE_DPAD_DOWN, alt = true, shift = true),
    Settings("Settings", KeyEvent.KEYCODE_COMMA, ctrl = true),
    Close("Close", KeyEvent.KEYCODE_ESCAPE);

    companion object {
        fun of(key: Int, ctrl: Boolean, alt: Boolean, shift: Boolean): Shortcut? = when (key) {
            // With or without Ctrl and Shift, on every layout and the number pad, like the Mac's ⌘+ and ⌘=.
            KeyEvent.KEYCODE_PLUS, KeyEvent.KEYCODE_EQUALS, KeyEvent.KEYCODE_NUMPAD_ADD -> ZoomIn.takeUnless { alt }
            KeyEvent.KEYCODE_MINUS, KeyEvent.KEYCODE_NUMPAD_SUBTRACT -> ZoomOut.takeUnless { alt }
            KeyEvent.KEYCODE_T if !alt && !(ctrl && shift) -> Today
            else -> entries.firstOrNull { it.key == key && it.ctrl == ctrl && it.alt == alt && it.shift == shift }
        }
    }
}
