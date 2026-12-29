package com.vuhpquang.calslide.core

import java.net.URI

/**
 * The first web link worth a button in an event: a known meeting host first, else any web link. Invites are written
 * by other people, so hosts come from a real parser and links that hide theirs behind `user:password@` are dropped.
 */
object MeetingLink {
    private val URL = Regex("""https?://[^\s<>"')\]]+""")
    private val HOSTS = listOf("meet.google.com", "zoom.us", "teams.microsoft.com", "teams.live.com", "webex.com", "whereby.com")

    fun find(vararg texts: String?): String? {
        val links = texts.filterNotNull().flatMap { t -> URL.findAll(t).map { it.value.trimEnd('.', ',', ';') } }
            .filter { host(it) != null }
        return links.firstOrNull { isMeeting(it) } ?: links.firstOrNull()
    }

    fun isMeeting(link: String): Boolean {
        val host = host(link) ?: return false
        return HOSTS.any { host == it || host.endsWith(".$it") }
    }

    /** The host a browser would open, or null when the link is malformed or carries a user name. */
    fun host(link: String): String? = runCatching { URI(link) }.getOrNull()
        ?.takeIf { it.rawUserInfo == null && '@' !in it.rawAuthority.orEmpty() && '\\' !in link }
        ?.host?.lowercase()?.ifEmpty { null }

    /** Google and Exchange send notes as HTML; show them as text. */
    fun plainNotes(notes: String?): String? = notes
        ?.replace(Regex("(?i)<br\\s*/?>|</p>|</div>|</li>"), "\n")
        ?.replace(Regex("<[^>]+>"), "")
        ?.replace("&nbsp;", " ")?.replace("&lt;", "<")?.replace("&gt;", ">")
        ?.replace("&quot;", "\"")?.replace("&#39;", "'")?.replace("&amp;", "&")
        ?.replace(Regex("\n{3,}"), "\n\n")?.trim()?.ifEmpty { null }
}
