package com.vuhpquang.calslide

import android.app.UiAutomation
import android.graphics.Rect
import android.os.SystemClock
import android.view.accessibility.AccessibilityNodeInfo

/** Where the days are drawn, in px: the element that offers TalkBack the next day. */
fun UiAutomation.days(): Rect {
    fun find(node: AccessibilityNodeInfo?): AccessibilityNodeInfo? {
        if (node == null) return null
        if (node.actionList.any { it.label == "Next day" }) return node
        for (i in 0 until node.childCount) find(node.getChild(i))?.let { return it }
        return null
    }
    val end = SystemClock.uptimeMillis() + 10_000
    while (SystemClock.uptimeMillis() < end) {
        clearCache() // or a node keeps the bounds it had before the days changed their width
        find(rootInActiveWindow)?.let { node -> return Rect().also(node::getBoundsInScreen) }
        SystemClock.sleep(200)
    }
    error("no days on screen")
}
