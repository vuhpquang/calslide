package com.vuhpquang.calslide.usage

import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.sync.Mutex
import kotlinx.coroutines.sync.withLock
import kotlinx.serialization.json.Json
import kotlinx.serialization.json.JsonArray
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.JsonPrimitive
import kotlinx.serialization.json.buildJsonObject
import kotlinx.serialization.json.put
import java.time.Instant
import java.time.LocalDate
import java.time.ZoneId

/*
 * Pulse: anonymous usage analytics (hub rule `pulse.md`, wire format in the Pulse spec
 * `projects/pulse/docs/superpowers/specs/2026-12-20-pulse-design.md`): never calendar names, titles, dates or any
 * other content, and an install id that is a random UUID.
 * Everything here is pure or behind [PulseStore] / a send function, so it is unit-tested.
 */

const val PULSE_URL = "https://pulse.vuhpquang.com/e"
const val PULSE_SOURCE = "calslide-android"

object PulseLimits {
    const val QUEUE_CAP = 1000
    const val DAILY_CAP = 500
    const val BATCH = 100
    const val MAX_BODY_BYTES = 60_000
    const val MAX_PROPS = 16
    const val MAX_STRING = 200
    const val MIN_FLUSH_INTERVAL_MS = 60_000L
    const val BACKOFF_MIN_MS = 60_000L
    const val BACKOFF_MAX_MS = 6 * 60 * 60_000L
}

private val NAME = Regex("^[a-z][a-z0-9_]{1,47}$")
private val PROP_KEY = Regex("^[a-zA-Z][a-zA-Z0-9_]{0,31}$")

fun isValidPulseName(name: String): Boolean = NAME.matches(name)

/**
 * Flat props the server accepts: valid keys, strings cut to 200 chars, finite numbers, booleans;
 * anything else is left out, and at most 16 keys. Null when nothing is left.
 */
fun cleanPulseProps(props: Map<String, Any?>): JsonObject? {
    val out = LinkedHashMap<String, JsonPrimitive>()
    for ((k, v) in props) {
        if (out.size == PulseLimits.MAX_PROPS) break
        if (!PROP_KEY.matches(k)) continue
        val p = when (v) {
            is String -> JsonPrimitive(v.take(PulseLimits.MAX_STRING))
            is Boolean -> JsonPrimitive(v)
            is Int, is Long, is Short, is Byte -> JsonPrimitive(v as Number)
            is Double -> if (v.isFinite()) JsonPrimitive(v) else null
            is Float -> if (v.isFinite()) JsonPrimitive(v) else null
            else -> null
        } ?: continue
        out[k] = p
    }
    return if (out.isEmpty()) null else JsonObject(out)
}

/** One queued event as a JSON line; null when the name is invalid. */
fun pulseEventJson(name: String, atMs: Long, props: Map<String, Any?> = emptyMap()): String? {
    if (!isValidPulseName(name)) return null
    return buildJsonObject {
        put("name", name)
        put("at", Instant.ofEpochMilli(atMs).toString())
        cleanPulseProps(props)?.let { put("props", it) }
    }.toString()
}

/** The `client` block: who is sending. [id] is the install id (a random UUID, never a hardware id). */
data class PulseClientInfo(
    val id: String,
    val version: String,
    val build: String,
    val os: String = "Android",
    val osVersion: String,
    val model: String,
    val arch: String?,
    val locale: String,
    val tz: String,
    val screen: String,
) {
    fun toJson(): JsonObject = buildJsonObject {
        put("id", id.take(64))
        put("version", version.take(40))
        put("build", build.take(40))
        put("os", os.take(40))
        put("osVersion", osVersion.take(40))
        put("model", model.take(60))
        arch?.let { put("arch", it.take(20)) }
        put("locale", locale.take(35))
        put("tz", tz.take(60))
        put("screen", screen.take(20))
    }
}

/** `POST /e` body: `{"source", "client", "events": [...]}`. Event lines come from [pulseEventJson]. */
fun pulseBody(source: String, client: PulseClientInfo, events: List<String>): String = buildJsonObject {
    put("source", source)
    put("client", client.toJson())
    put("events", JsonArray(events.map { Json.parseToJsonElement(it) }))
}.toString()

enum class PulseOutcome { Sent, Drop, Retry }

/** 2xx: sent. 4xx other than 429: the server will never take it, drop. Network error (null), 429, 5xx: retry later. */
fun pulseOutcome(status: Int?): PulseOutcome = when {
    status == null -> PulseOutcome.Retry
    status in 200..299 -> PulseOutcome.Sent
    status == 429 -> PulseOutcome.Retry
    status in 400..499 -> PulseOutcome.Drop
    else -> PulseOutcome.Retry
}

/** 1 min, doubling, at most 6 h. [current] 0 = no failure yet. */
fun nextPulseBackoff(current: Long): Long =
    if (current <= 0) PulseLimits.BACKOFF_MIN_MS else (current * 2).coerceAtMost(PulseLimits.BACKOFF_MAX_MS)

/** `app_updated` props (from, to) when the version changed since the last run; first run (no [last]) = nothing. */
fun pulseVersionChange(last: String?, current: String): Pair<String, String>? =
    if (last != null && last != current) last to current else null

/** Events counted today (local day, `yyyy-MM-dd`). */
data class PulseDayCount(val day: String, val count: Int)

/** Whether one more event fits today's cap, and the count after taking it. A new day starts at 0. */
fun admitPulseEvent(state: PulseDayCount?, today: String, cap: Int = PulseLimits.DAILY_CAP): Pair<Boolean, PulseDayCount> {
    val count = if (state?.day == today) state.count else 0
    return if (count >= cap) false to PulseDayCount(today, count) else true to PulseDayCount(today, count + 1)
}

/** Appends [line], dropping the oldest so at most [cap] remain. */
fun appendCapped(queue: List<String>, line: String, cap: Int = PulseLimits.QUEUE_CAP): List<String> {
    val next = queue + line
    return if (next.size > cap) next.drop(next.size - cap) else next
}

/** Removes a sent batch: from the head when it is still there, else line by line (the queue moved meanwhile). */
fun removeSent(queue: List<String>, batch: List<String>): List<String> {
    if (queue.take(batch.size) == batch) return queue.drop(batch.size)
    val rest = queue.toMutableList()
    batch.forEach { rest.remove(it) }
    return rest
}

/** Where the queue and the bookkeeping live (a file + prefs on the phone, memory in tests). */
interface PulseStore {
    fun readQueue(): List<String>
    fun writeQueue(lines: List<String>)
    var dayCount: PulseDayCount?
    var backoffMs: Long
    var retryAt: Long
}

/**
 * The client: [track] queues (never sends), [flush] sends batches of ≤ 100, at most once a minute,
 * honouring the backoff. [enabled] off = nothing is queued; [canSend] off (debug builds) = queued, never sent.
 * [send] returns the HTTP status, or null on a network error; it must not throw for those.
 */
class PulseClient(
    private val store: PulseStore,
    private val client: () -> PulseClientInfo,
    private val send: suspend (String) -> Int?,
    private val enabled: () -> Boolean,
    private val canSend: () -> Boolean,
    private val now: () -> Long = System::currentTimeMillis,
    private val zone: () -> ZoneId = ZoneId::systemDefault,
    private val source: String = PULSE_SOURCE,
) {
    private val lock = Any()
    private val flushLock = Mutex()
    private var lastFlushAt = Long.MIN_VALUE / 2

    /** Queues one event. False when off, invalid, or over today's cap. */
    fun track(name: String, props: Map<String, Any?> = emptyMap(), atMs: Long = now()): Boolean {
        if (!enabled()) return false
        val line = pulseEventJson(name, atMs, props) ?: return false
        synchronized(lock) {
            val today = LocalDate.ofInstant(Instant.ofEpochMilli(now()), zone()).toString()
            val (ok, count) = admitPulseEvent(store.dayCount, today)
            store.dayCount = count
            if (!ok) return false
            store.writeQueue(appendCapped(store.readQueue(), line))
        }
        return true
    }

    /** Sharing turned off: forget everything still waiting. */
    fun clear() = synchronized(lock) {
        store.writeQueue(emptyList())
        store.backoffMs = 0
        store.retryAt = 0
    }

    fun queued(): List<String> = synchronized(lock) { store.readQueue() }

    suspend fun flush() = flushLock.withLock {
        if (!enabled() || !canSend()) return@withLock
        val t = now()
        if (t < store.retryAt || t - lastFlushAt < PulseLimits.MIN_FLUSH_INTERVAL_MS) return@withLock
        lastFlushAt = t
        while (true) {
            var batch = synchronized(lock) { store.readQueue().take(PulseLimits.BATCH) }
            if (batch.isEmpty()) return@withLock
            var body = pulseBody(source, client(), batch)
            while (body.toByteArray().size > PulseLimits.MAX_BODY_BYTES && batch.size > 1) {
                batch = batch.take(batch.size / 2)
                body = pulseBody(source, client(), batch)
            }
            val status = try {
                send(body)
            } catch (e: CancellationException) {
                throw e
            } catch (e: Exception) {
                null
            }
            when (pulseOutcome(status)) {
                PulseOutcome.Sent, PulseOutcome.Drop -> synchronized(lock) {
                    store.writeQueue(removeSent(store.readQueue(), batch))
                    store.backoffMs = 0
                    store.retryAt = 0
                }
                PulseOutcome.Retry -> {
                    val b = nextPulseBackoff(store.backoffMs)
                    store.backoffMs = b
                    store.retryAt = now() + b
                    return@withLock
                }
            }
        }
    }
}
