package com.vuhpquang.calslide.usage

import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test

class FeatureThrottleTest {
    @Test fun oneEventPerFeatureAndTenMinutes() {
        val t = FeatureThrottle()
        assertTrue(t.allows(Feature.DayOpened, 0))
        assertFalse(t.allows(Feature.DayOpened, 9 * 60_000))
        assertTrue(t.allows(Feature.Zoom, 9 * 60_000))
        assertTrue(t.allows(Feature.DayOpened, 10 * 60_000))
    }

    /** The dashboards group by these: adding is fine, changing one is not. */
    @Test fun idsAreAFileFormat() = assertEquals(
        listOf("day_opened", "page_navigation", "zoom", "today", "year_band", "time_slots", "calendar_filter", "event_details", "settings", "pen_hover", "keyboard_shortcuts", "day_summary", "highlight_editor", "view_timeline", "view_tiles", "widget"),
        Feature.entries.map { it.id },
    )
}
