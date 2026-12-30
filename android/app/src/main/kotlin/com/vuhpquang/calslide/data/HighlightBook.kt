package com.vuhpquang.calslide.data

import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.setValue
import com.vuhpquang.calslide.core.Highlight
import com.vuhpquang.calslide.core.HighlightColor
import com.vuhpquang.calslide.core.Highlights
import com.vuhpquang.calslide.usage.Feature
import java.time.LocalDate
import java.util.UUID

/** The highlighted days, the one being edited, and the last one deleted. Kept on this device; no calendar knows of them. */
class HighlightBook(private val prefs: Prefs, private val used: (Feature) -> Unit) {
    /** A deleted highlight and the place it had. */
    class Deleted(val highlight: Highlight, val index: Int)

    /** What the editor holds, null while it is closed. */
    var draft by mutableStateOf<Highlight?>(null)
        private set
    /** Set until its Undo has come and gone. */
    var deleted by mutableStateOf<Deleted?>(null)
        private set

    val all: List<Highlight> get() = prefs.highlights
    /** What the days show: the draft stands in for its saved self, so an edit is seen as it is made. */
    val shown: List<Highlight> get() = draft?.let { Highlights.saved(all, it) } ?: all
    val isNew: Boolean get() = draft?.let { d -> all.none { it.id == d.id } } == true

    fun create(day: LocalDate) = edit(Highlight(UUID.randomUUID(), "", HighlightColor.Blue, day, day))

    fun edit(highlight: Highlight) {
        used(Feature.HighlightEditor)
        draft = highlight
    }

    fun change(edited: Highlight) {
        if (draft?.id == edited.id) draft = edited
    }

    fun save() {
        prefs.highlights = shown
        draft = null
    }

    fun cancel() {
        draft = null
    }

    fun delete() {
        val index = all.indexOfFirst { it.id == draft?.id }
        draft = null
        if (index < 0) return
        deleted = Deleted(all[index], index)
        prefs.highlights = all - all[index]
    }

    fun undoDelete() {
        deleted?.let { prefs.highlights = Highlights.restored(all, it.highlight, it.index) }
        deleted = null
    }

    fun forgetDeleted() {
        deleted = null
    }
}
