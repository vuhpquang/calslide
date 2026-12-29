package com.vuhpquang.calslide.core

/**
 * What fits in the window, from its size and never from the device: a tablet in a third of a split screen is a
 * phone, and a phone on its side is too short for panes.
 */
enum class WindowLayout {
    /** The phone's layout. */
    Compact,
    /** The Mac's toolbar and popover; the calendars still come as a sheet. */
    Medium,
    /** Room for the calendars beside the timeline. */
    Expanded;

    companion object {
        const val MEDIUM_FROM = 600.0
        const val EXPANDED_FROM = 840.0
        /** From here the calendars show until the owner hides them. */
        const val SIDEBAR_FROM = 1000.0
        private const val MIN_HEIGHT = 480.0

        fun of(width: Double, height: Double): WindowLayout = when {
            width < MEDIUM_FROM || height < MIN_HEIGHT -> Compact
            width < EXPANDED_FROM -> Medium
            else -> Expanded
        }

        /** [choice] is what the owner last picked, null when never. */
        fun showsSidebar(width: Double, height: Double, choice: Boolean?): Boolean =
            of(width, height) == Expanded && (choice ?: (width >= SIDEBAR_FROM))
    }
}
