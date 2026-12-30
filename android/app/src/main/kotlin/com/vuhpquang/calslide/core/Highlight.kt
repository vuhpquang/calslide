package com.vuhpquang.calslide.core

import kotlinx.serialization.json.Json
import kotlinx.serialization.json.JsonArray
import kotlinx.serialization.json.JsonNull
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.JsonPrimitive
import kotlinx.serialization.json.buildJsonArray
import kotlinx.serialization.json.buildJsonObject
import kotlinx.serialization.json.put
import java.time.LocalDate
import java.time.temporal.ChronoUnit
import java.util.UUID

/** A highlight's preset colours. The [id]s are a file format shared with the Mac: never rename. */
enum class HighlightColor(val id: String) {
    Red("red"), Orange("orange"), Yellow("yellow"), Green("green"), Teal("teal"), Blue("blue"), Purple("purple"), Pink("pink"), Gray("gray");

    companion object {
        /** An unknown id (from a newer version) reads as gray. */
        fun of(id: String?): HighlightColor = entries.firstOrNull { it.id == id } ?: Gray
    }
}

/** Days the owner marked, first and last included. CalSlide's own data: it never reaches a calendar. */
data class Highlight(val id: UUID, val label: String, val color: HighlightColor, val start: LocalDate, val end: LocalDate) {
    /** Days covered; 1 to [MAX_DAYS] once [sanitized]. */
    val dayCount: Int get() = ChronoUnit.DAYS.between(start, end).toInt() + 1

    /** Label trimmed, a reversed range swapped, a long one cut at its end. */
    fun sanitized(): Highlight {
        val first = minOf(start, end)
        val last = minOf(maxOf(start, end), first.plusDays(MAX_DAYS - 1L))
        return copy(label = label.trim(), start = first, end = last)
    }

    fun dayRange(indexer: DayIndexer): IntRange = indexer.index(start).let { it..maxOf(it, indexer.index(end)) }

    companion object {
        const val MAX_DAYS = 366
    }
}

/** A highlight's label pill: the days it spans in view, and its row. */
data class HighlightBar(val highlight: Highlight, val firstDay: Int, val lastDay: Int, val row: Int)

object Highlights {
    /** The ones on [day], oldest first. For every day of a frame, use [HighlightIndex]. */
    fun covering(day: Int, highlights: List<Highlight>, indexer: DayIndexer): List<Highlight> = highlights.filter { day in it.dayRange(indexer) }

    /**
     * Rows for the pills of the highlights with a label, cut to [visible]: first fit in start order, so ones that
     * overlap get rows of their own.
     */
    fun bars(highlights: List<Highlight>, visible: IntRange, indexer: DayIndexer): List<HighlightBar> {
        class Span(val highlight: Highlight, val first: Int, val last: Int)
        val spans = highlights.filter { it.label.isNotEmpty() }.mapNotNull { h ->
            val r = h.sanitized().dayRange(indexer)
            if (r.last < visible.first || r.first > visible.last) null else Span(h, maxOf(r.first, visible.first), minOf(r.last, visible.last))
        }.sortedWith(compareBy<Span> { it.first }.thenByDescending { it.last })
        val rowEnds = ArrayList<Int>()
        return spans.map { s ->
            var row = rowEnds.indexOfFirst { it < s.first }
            if (row >= 0) rowEnds[row] = s.last else {
                rowEnds.add(s.last)
                row = rowEnds.size - 1
            }
            HighlightBar(s.highlight, s.first, s.last, row)
        }
    }

    // MARK: the stored format, the same JSON as the Mac's (`CalSlideCore/Highlight.swift`): add fields, never rename

    fun encode(highlights: List<Highlight>): String = buildJsonArray {
        for (h in highlights) add(buildJsonObject {
            put("id", h.id.toString().uppercase())
            put("label", h.label)
            put("color", h.color.id)
            put("start", h.start.toString())
            put("end", h.end.toString())
        })
    }.toString()

    /** Skips entries it can't read; anything that isn't a list gives none. The result is [Highlight.sanitized]. */
    fun decode(text: String): List<Highlight> {
        val items = runCatching { Json.parseToJsonElement(text) }.getOrNull() as? JsonArray ?: return emptyList()
        return items.mapNotNull { runCatching { read(it as JsonObject) }.getOrNull()?.sanitized() }
    }

    private fun read(o: JsonObject): Highlight {
        fun string(key: String): String? = when (val v = o[key]) {
            null, JsonNull -> null
            else -> (v as JsonPrimitive).also { require(it.isString) }.content
        }
        return Highlight(
            string("id")?.let(UUID::fromString) ?: UUID.randomUUID(), string("label").orEmpty(), HighlightColor.of(string("color")),
            date(string("start")), date(string("end")),
        )
    }

    private val DATE = Regex("""\d{4}-\d{2}-\d{2}""")

    /** `yyyy-MM-dd` and a real date in the years 1 to 9999, as the Mac's `CalendarDate`; anything else throws. */
    private fun date(text: String?): LocalDate {
        require(text != null && DATE.matches(text))
        return LocalDate.parse(text).also { require(it.year >= 1) }
    }
}

/** Day → its highlights, built once per list so that no frame converts dates. The last one made gives the tint. */
class HighlightIndex(highlights: List<Highlight>, indexer: DayIndexer) {
    private val byDay = HashMap<Int, MutableList<Highlight>>().apply {
        for (h in highlights) for (d in h.sanitized().dayRange(indexer)) getOrPut(d) { ArrayList(1) }.add(h)
    }

    fun on(day: Int): List<Highlight> = byDay[day].orEmpty()
    fun tint(day: Int): HighlightColor? = byDay[day]?.last()?.color
}
