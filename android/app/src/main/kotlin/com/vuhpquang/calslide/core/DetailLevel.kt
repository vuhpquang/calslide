package com.vuhpquang.calslide.core

/** How much of an event a column of a given width (dp) can show. */
enum class DetailLevel {
    Density, Tick, Title, Full;

    companion object {
        fun forColumnWidth(w: Double): DetailLevel = when {
            w >= 120 -> Full
            w >= 56 -> Title
            w >= 6 -> Tick
            else -> Density
        }
    }
}
