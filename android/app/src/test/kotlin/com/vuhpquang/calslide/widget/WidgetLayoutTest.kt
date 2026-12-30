package com.vuhpquang.calslide.widget

import org.junit.Assert.assertEquals
import org.junit.Test
import java.io.File
import javax.xml.parsers.DocumentBuilderFactory

/** A launcher inflates a widget only from the views marked `@RemoteView`; any other shows "Can't load widget" and no build notices. */
class WidgetLayoutTest {
    private val allowed = setOf(
        "FrameLayout", "LinearLayout", "RelativeLayout", "GridLayout", "TextView", "ImageView", "ImageButton", "Button",
        "ProgressBar", "Chronometer", "TextClock", "ViewFlipper", "ListView", "GridView", "StackView",
    )

    @Test fun aLauncherCanInflateIt() {
        val layouts = File("src/main/res/layout").listFiles().orEmpty().filter { it.name.startsWith("widget_") }
        assertEquals(listOf("widget_days.xml"), layouts.map { it.name })
        for (file in layouts) {
            val all = DocumentBuilderFactory.newInstance().newDocumentBuilder().parse(file).getElementsByTagName("*")
            val views = (0 until all.length).map { all.item(it).nodeName }
            assertEquals(file.name, emptyList<String>(), views.filterNot { it in allowed })
        }
    }
}
