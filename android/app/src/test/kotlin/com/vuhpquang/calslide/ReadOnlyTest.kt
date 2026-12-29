package com.vuhpquang.calslide

import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Test
import java.io.File

/**
 * CalSlide never writes to a calendar (owner's choice, like the Mac's ReadOnlyTests). These scan every source set
 * (main, debug, release), comments included, so a write can't slip in anywhere.
 */
class ReadOnlyTest {
    private val src = File("src").also { check(it.isDirectory) { "run from android/app" } }
    private val files = src.walkTopDown().filter { it.isFile && !it.invariantSeparatorsPath.contains("/test/") }.toList()
    private val kotlin = files.filter { it.extension == "kt" || it.extension == "java" }
    private val provider = "CalendarProvider.kt"

    @Test fun noManifestAsksForWriteAccess() {
        val manifests = files.filter { it.name == "AndroidManifest.xml" }
        assertTrue(manifests.isNotEmpty())
        for (f in manifests) assertTrue("$f", !f.readText().contains("WRITE_CALENDAR"))
        for (f in kotlin) assertTrue("$f", !f.readText().contains("WRITE_CALENDAR"))
    }

    @Test fun onlyOneFileTouchesTheProvider() {
        val users = kotlin.filter { f -> f.readText().let { "CalendarContract" in it || "com.android.calendar" in it || "contentResolver" in it } }
        assertEquals(listOf(provider), users.map { it.name })
    }

    @Test fun theProviderFileOnlyReads() {
        val text = kotlin.single { it.name == provider }.readText().lowercase()
        for (call in listOf(
            ".insert(", ".update(", ".delete(", "applybatch", "bulkinsert", "contentprovideroperation", "contentvalues",
            "caller_is_syncadapter", "openoutputstream", "openfiledescriptor", "action_insert", "action_edit", "asyncqueryhandler",
        )) assertTrue("$provider contains $call", call !in text)
    }
}
