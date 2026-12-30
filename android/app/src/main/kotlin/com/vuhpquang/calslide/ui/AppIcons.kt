package com.vuhpquang.calslide.ui

import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.PathFillType
import androidx.compose.ui.graphics.SolidColor
import androidx.compose.ui.graphics.vector.ImageVector
import androidx.compose.ui.graphics.vector.addPathNodes
import androidx.compose.ui.unit.dp

/** The icons Material doesn't have, drawn in the weight of its outlined ones (24 × 24). */
object AppIcons {
    /** A day as a band of hours over its list: the day's summary. Also drawn on the canvas. */
    const val RIBBON = "M4 4h16c1.1 0 2 .9 2 2v3c0 1.1-.9 2-2 2H4c-1.1 0-2-.9-2-2V6c0-1.1.9-2 2-2z" +
        "M4 6v3h4V6zM10 6v3h4V6zM16 6v3h4V6zM2 14h20v2H2zM2 18h13v2H2z"

    /** Days side by side, one of them open. */
    val Days: ImageVector by lazy {
        icon("Days", "M3 4h2v16H3zM19 4h2v16h-2zM9 4h6c1.1 0 2 .9 2 2v12c0 1.1-.9 2-2 2H9c-1.1 0-2-.9-2-2V6c0-1.1.9-2 2-2zM9 6v12h6V6z")
    }

    val Month: ImageVector by lazy {
        icon(
            "Month", "M20 4H4c-1.1 0-2 .9-2 2v12c0 1.1.9 2 2 2h16c1.1 0 2-.9 2-2V6c0-1.1-.9-2-2-2zM8 11H4V6h4v5zm6 0h-4V6h4v5zm6 0h-4V6h4v5z" +
                "M8 18H4v-5h4v5zm6 0h-4v-5h4v5zm6 0h-4v-5h4v5z",
        )
    }

    private fun icon(name: String, path: String) = ImageVector.Builder(name, 24.dp, 24.dp, 24f, 24f)
        .addPath(addPathNodes(path), fill = SolidColor(Color.Black), pathFillType = PathFillType.EvenOdd).build()
}
