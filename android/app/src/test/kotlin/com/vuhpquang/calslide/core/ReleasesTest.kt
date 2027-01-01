package com.vuhpquang.calslide.core

import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Test

class ReleasesTest {
    private fun release(tag: String, asset: String, draft: Boolean = false, host: String = Releases.DOWNLOAD_PREFIX) =
        """{"tag_name":"$tag","draft":$draft,"prerelease":false,"body":"## What's new\n- x",
           "assets":[{"name":"$asset","browser_download_url":"$host$tag/$asset"}]}"""

    @Test fun ignoresTheMacReleasesInTheSameRepo() {
        val json = "[" + listOf(
            release("v9.0.0", "CalSlide.dmg"),
            release("android-v0.1.0", "CalSlide-0.1.0-android.apk"),
            release("android-v0.2.0", "CalSlide-0.2.0-android.apk"),
            release("android-v0.10.0", "CalSlide-0.10.0-android.apk", draft = true),
            release("android-v0.3.0", "other.apk"),
        ).joinToString(",") + "]"
        assertEquals("0.2.0", Releases.newest(Releases.parse(json))?.version)
    }

    @Test fun ignoresDownloadsFromElsewhere() {
        val json = "[" + release("android-v1.0.0", "CalSlide-1.0.0-android.apk", host = "https://example.com/") + "]"
        assertNull(Releases.newest(Releases.parse(json)))
    }

    @Test fun comparesNumerically() {
        assertEquals(1, Releases.compareVersions("0.10.0", "0.9.9"))
        assertEquals(0, Releases.compareVersions("1.0.0", "1.0"))
        assertEquals(-1, Releases.compareVersions("0.1.0", "0.1.1"))
        assertEquals(1, Releases.compareVersions("1.0.0", "0.5.0"))
        assertEquals(1, Releases.compareVersions("1.0.0", "0.99.99"))
    }

    /** Anyone can send an invite: a link must not pass for a meeting host it doesn't open. */
    @Test fun disguisedLinksAreNotOffered() {
        for (bad in listOf("https://zoom.us:x@evil.example/j/1", "https://zoom.us@evil.example/j/1", "https://meet.google.com%2F@evil.example/", "https://zoom.us\\\\@evil.example/")) {
            assertEquals(bad, false, MeetingLink.isMeeting(bad))
            assertNull(bad, MeetingLink.find(bad))
        }
        assertEquals(false, MeetingLink.isMeeting("https://zoom.us.evil.example/j/1"))
        assertEquals("us02web.zoom.us", MeetingLink.host("https://us02web.zoom.us:443/j/1?pwd=a"))
        assertEquals(true, MeetingLink.isMeeting("https://us02web.zoom.us:443/j/1?pwd=a"))
    }

    @Test fun meetingLinks() {
        assertEquals(
            "https://meet.google.com/abc-defg-hij",
            MeetingLink.find("https://docs.google.com/x", "Join: https://meet.google.com/abc-defg-hij."),
        )
        assertEquals("https://example.com/a", MeetingLink.find(null, "see https://example.com/a"))
        assertNull(MeetingLink.find("Room 4", null))
        assertEquals(false, MeetingLink.isMeeting("https://notzoom.us/j/1"))
        assertEquals("Hi\nthere & you", MeetingLink.plainNotes("<b>Hi</b><br>there &amp; you"))
        assertNull(MeetingLink.plainNotes("<p></p>"))
    }
}
