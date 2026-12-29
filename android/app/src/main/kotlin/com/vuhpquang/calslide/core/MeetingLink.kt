package com.vuhpquang.calslide.core

/** The first web link worth a button in an event: a known meeting host first, else any https link. */
object MeetingLink {
    private val URL = Regex("""https?://[^\s<>"')\]]+""")
    private val HOSTS = listOf("meet.google.com", "zoom.us", "teams.microsoft.com", "teams.live.com", "webex.com", "whereby.com")

    fun find(vararg texts: String?): String? {
        val links = texts.filterNotNull().flatMap { t -> URL.findAll(t).map { it.value.trimEnd('.', ',', ';') } }
        return links.firstOrNull { isMeeting(it) } ?: links.firstOrNull()
    }

    fun isMeeting(link: String): Boolean {
        val host = link.substringAfter("://").substringBefore('/').substringBefore(':').lowercase()
        return HOSTS.any { host == it || host.endsWith(".$it") }
    }

    /** Google and Exchange send notes as HTML; show them as text. */
    fun plainNotes(notes: String?): String? = notes
        ?.replace(Regex("(?i)<br\\s*/?>|</p>|</div>|</li>"), "\n")
        ?.replace(Regex("<[^>]+>"), "")
        ?.replace("&nbsp;", " ")?.replace("&lt;", "<")?.replace("&gt;", ">")
        ?.replace("&quot;", "\"")?.replace("&#39;", "'")?.replace("&amp;", "&")
        ?.replace(Regex("\n{3,}"), "\n\n")?.trim()?.ifEmpty { null }
}
