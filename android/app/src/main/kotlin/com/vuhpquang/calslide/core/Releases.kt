package com.vuhpquang.calslide.core

import kotlinx.serialization.json.Json
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.booleanOrNull
import kotlinx.serialization.json.contentOrNull
import kotlinx.serialization.json.jsonArray
import kotlinx.serialization.json.jsonObject
import kotlinx.serialization.json.jsonPrimitive

data class Release(val version: String, val notes: String, val apkUrl: String)

/**
 * The Android releases among the repo's GitHub releases. The Mac app shares the repo and owns "Latest" and the
 * `vX.Y.Z` tags, so this reads the list and only ever looks at `android-vX.Y.Z` with its APK attached.
 */
object Releases {
    const val LIST_URL = "https://api.github.com/repos/vuhpquang/calslide/releases?per_page=50"
    const val DOWNLOAD_PREFIX = "https://github.com/vuhpquang/calslide/releases/download/"
    private val TAG = Regex("^android-v(\\d+\\.\\d+\\.\\d+)$")

    fun parse(json: String): List<Release> = Json.parseToJsonElement(json).jsonArray.mapNotNull { el ->
        val o = el.jsonObject
        if (o.flag("draft") || o.flag("prerelease")) return@mapNotNull null
        val version = TAG.find(o.text("tag_name") ?: "")?.groupValues?.get(1) ?: return@mapNotNull null
        val url = o["assets"]?.jsonArray.orEmpty().map { it.jsonObject }
            .firstOrNull { it.text("name") == "CalSlide-$version-android.apk" }
            ?.text("browser_download_url")
            ?.takeIf { it.startsWith(DOWNLOAD_PREFIX) } ?: return@mapNotNull null
        Release(version, o.text("body").orEmpty().trim(), url)
    }

    fun newest(releases: List<Release>): Release? = releases.maxWithOrNull { a, b -> compareVersions(a.version, b.version) }

    fun compareVersions(a: String, b: String): Int {
        val x = a.split('.').map { it.toIntOrNull() ?: 0 }
        val y = b.split('.').map { it.toIntOrNull() ?: 0 }
        for (i in 0 until maxOf(x.size, y.size)) {
            val c = x.getOrElse(i) { 0 }.compareTo(y.getOrElse(i) { 0 })
            if (c != 0) return c
        }
        return 0
    }

    private fun JsonObject.text(key: String): String? = this[key]?.jsonPrimitive?.contentOrNull
    private fun JsonObject.flag(key: String): Boolean = this[key]?.jsonPrimitive?.booleanOrNull ?: false
}
