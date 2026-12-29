package com.vuhpquang.calslide.core

/**
 * Tells a resting palm from a finger: while a pen is in range (hovering or touching), and for a moment after it
 * leaves, touches don't count. Times are the events' own, in milliseconds.
 */
class PalmGuard {
    private var seenAt = NEVER
    private var leftAt = NEVER

    fun penSeen(at: Long) {
        seenAt = at
        leftAt = NEVER
    }

    fun penLeft(at: Long) {
        if (seenAt == NEVER) return
        seenAt = NEVER
        leftAt = at
    }

    fun ignoresTouch(at: Long): Boolean = at - seenAt < STALE || at - leftAt < AFTER

    companion object {
        private const val NEVER = Long.MIN_VALUE / 2
        /** A hand lifts a little after its pen does. */
        const val AFTER = 400L
        /** A pen in a hand never holds this still: its leaving was missed, and fingers must work again. */
        const val STALE = 5_000L
    }
}
