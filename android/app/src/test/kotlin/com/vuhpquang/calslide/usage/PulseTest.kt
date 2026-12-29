package com.vuhpquang.calslide.usage

import kotlinx.coroutines.test.runTest
import kotlinx.serialization.json.Json
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.jsonArray
import kotlinx.serialization.json.jsonObject
import kotlinx.serialization.json.jsonPrimitive
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test
import java.time.ZoneId

class PulseTest {
    private class MemoryStore : PulseStore {
        var queue: List<String> = emptyList()
        override fun readQueue() = queue
        override fun writeQueue(lines: List<String>) { queue = lines }
        override var dayCount: PulseDayCount? = null
        override var backoffMs: Long = 0
        override var retryAt: Long = 0
    }

    private val info = PulseClientInfo(
        id = "4f6c2a1e-1111-2222-3333-444455556666", version = "0.5.0", build = "500",
        osVersion = "16", model = "Pixel 9", arch = "arm64-v8a", locale = "vi_VN", tz = "Asia/Ho_Chi_Minh", screen = "412x915",
    )

    // 2026-12-20T03:00:00Z = 10:00 in Ho Chi Minh.
    private val t0 = 1_797_735_600_000L

    private class Harness(
        val store: MemoryStore = MemoryStore(),
        var now: Long,
        var enabled: Boolean = true,
        var canSend: Boolean = true,
        val statuses: ArrayDeque<Int?> = ArrayDeque(),
    ) {
        val sent = mutableListOf<String>()
        fun client(info: PulseClientInfo) = PulseClient(
            store = store,
            client = { info },
            send = { body -> sent += body; if (statuses.isEmpty()) 202 else statuses.removeFirst() },
            enabled = { enabled },
            canSend = { canSend },
            now = { now },
            zone = { ZoneId.of("Asia/Ho_Chi_Minh") },
        )
    }

    private fun events(body: String) = Json.parseToJsonElement(body).jsonObject["events"]!!.jsonArray

    // --- Validation ---------------------------------------------------------------------------

    @Test fun `event names follow the server pattern`() {
        assertTrue(isValidPulseName("app_launched"))
        assertTrue(isValidPulseName("feature_opened"))
        assertFalse(isValidPulseName("App_launched"))
        assertFalse(isValidPulseName("a"))
        assertFalse(isValidPulseName("1abc"))
        assertFalse(isValidPulseName("has-dash"))
        assertFalse(isValidPulseName("a".repeat(49)))
        assertNull(pulseEventJson("Bad Name", t0))
    }

    @Test fun `props keep valid keys and values only, strings cut to 200, at most 16`() {
        val props = cleanPulseProps(
            mapOf(
                "app" to "zentask-android", "n" to 3, "ok" to true, "ratio" to 0.5,
                "bad-key" to "x", "1st" to "x", "nan" to Double.NaN, "inf" to Float.POSITIVE_INFINITY,
                "nothing" to null, "list" to listOf(1), "long" to "x".repeat(300),
            ),
        )!!
        assertEquals(setOf("app", "n", "ok", "ratio", "long"), props.keys)
        assertEquals(200, props["long"]!!.jsonPrimitive.content.length)
        val many = (1..20).associate { "k$it" to it }
        assertEquals(16, cleanPulseProps(many)!!.size)
        assertNull(cleanPulseProps(mapOf("bad key" to 1)))
    }

    // --- JSON shape ---------------------------------------------------------------------------

    @Test fun `event json is name, ISO at and props`() {
        assertEquals(
            """{"name":"feature_opened","at":"2026-12-20T03:00:00Z","props":{"feature":"history"}}""",
            pulseEventJson("feature_opened", t0, mapOf("feature" to "history")),
        )
        assertEquals("""{"name":"app_launched","at":"2026-12-20T03:00:00Z"}""", pulseEventJson("app_launched", t0))
    }

    @Test fun `body matches the wire format exactly`() {
        val body = pulseBody(PULSE_SOURCE, info, listOf(pulseEventJson("app_launched", t0)!!))
        assertEquals(
            """{"source":"calslide-android","client":{"id":"4f6c2a1e-1111-2222-3333-444455556666","version":"0.5.0",""" +
                """"build":"500","os":"Android","osVersion":"16","model":"Pixel 9","arch":"arm64-v8a","locale":"vi_VN",""" +
                """"tz":"Asia/Ho_Chi_Minh","screen":"412x915"},"events":[{"name":"app_launched","at":"2026-12-20T03:00:00Z"}]}""",
            body,
        )
    }

    @Test fun `client fields are cut to the server's limits`() {
        val c = info.copy(model = "m".repeat(100), locale = "l".repeat(50), arch = null).toJson()
        assertEquals(60, c["model"]!!.jsonPrimitive.content.length)
        assertEquals(35, c["locale"]!!.jsonPrimitive.content.length)
        assertFalse("arch" in c)
    }

    // --- app_updated ----------------------------------------------------------------------------

    @Test fun `app_updated only when the version changed, never on first run`() {
        assertNull(pulseVersionChange(null, "0.5.0"))
        assertNull(pulseVersionChange("0.5.0", "0.5.0"))
        assertEquals("0.4.0" to "0.5.0", pulseVersionChange("0.4.0", "0.5.0"))
    }

    // --- Queue, cap ---------------------------------------------------------------------------

    @Test fun `queue keeps the newest 1000`() {
        var q = (1..1000).map { "e$it" }
        q = appendCapped(q, "e1001")
        assertEquals(1000, q.size)
        assertEquals("e2", q.first())
        assertEquals("e1001", q.last())
    }

    @Test fun `500 events per day, counter resets the next day`() {
        val h = Harness(now = t0)
        val c = h.client(info)
        repeat(500) { assertTrue(c.track("app_launched")) }
        assertFalse(c.track("app_launched"))
        assertEquals(500, h.store.queue.size)
        h.now = t0 + 24 * 60 * 60_000L
        assertTrue(c.track("app_launched"))
        assertEquals(PulseDayCount("2026-12-21", 1), h.store.dayCount)
    }

    @Test fun `invalid events are not queued and don't count`() {
        val h = Harness(now = t0)
        assertFalse(h.client(info).track("Not valid"))
        assertTrue(h.store.queue.isEmpty())
        assertNull(h.store.dayCount)
    }

    @Test fun `disabled queues nothing and sends nothing, clear empties the queue`() = runTest {
        val h = Harness(now = t0)
        val c = h.client(info)
        c.track("app_launched")
        h.enabled = false
        assertFalse(c.track("feature_opened", mapOf("feature" to "history")))
        c.flush()
        assertTrue(h.sent.isEmpty())
        c.clear()
        assertTrue(h.store.queue.isEmpty())
    }

    @Test fun `debug without the flag queues but never sends`() = runTest {
        val h = Harness(now = t0, canSend = false)
        val c = h.client(info)
        c.track("app_launched")
        c.flush()
        assertTrue(h.sent.isEmpty())
        assertEquals(1, h.store.queue.size)
    }

    // --- Batching -----------------------------------------------------------------------------

    @Test fun `250 events go out as 100, 100, 50 in order`() = runTest {
        val h = Harness(now = t0)
        val c = h.client(info)
        repeat(250) { i -> c.track("feature_opened", mapOf("feature" to "f$i"), atMs = t0 + i) }
        c.flush()
        assertEquals(listOf(100, 100, 50), h.sent.map { events(it).size })
        val first = events(h.sent.first())[0].jsonObject["props"] as JsonObject
        assertEquals("f0", first["feature"]!!.jsonPrimitive.content)
        assertTrue(h.store.queue.isEmpty())
    }

    @Test fun `at most one flush a minute`() = runTest {
        val h = Harness(now = t0)
        val c = h.client(info)
        c.track("app_launched")
        c.flush()
        c.track("app_launched")
        h.now = t0 + 30_000
        c.flush()
        assertEquals(1, h.sent.size)
        h.now = t0 + 61_000
        c.flush()
        assertEquals(2, h.sent.size)
    }

    // --- Retry / drop -------------------------------------------------------------------------

    @Test fun `outcomes by status`() {
        assertEquals(PulseOutcome.Sent, pulseOutcome(202))
        assertEquals(PulseOutcome.Sent, pulseOutcome(200))
        assertEquals(PulseOutcome.Drop, pulseOutcome(400))
        assertEquals(PulseOutcome.Drop, pulseOutcome(413))
        assertEquals(PulseOutcome.Retry, pulseOutcome(429))
        assertEquals(PulseOutcome.Retry, pulseOutcome(500))
        assertEquals(PulseOutcome.Retry, pulseOutcome(503))
        assertEquals(PulseOutcome.Retry, pulseOutcome(null))
    }

    @Test fun `backoff doubles from 1 minute up to 6 hours`() {
        var b = 0L
        val seen = (1..12).map { b = nextPulseBackoff(b); b }
        assertEquals(60_000L, seen[0])
        assertEquals(120_000L, seen[1])
        assertEquals(6 * 60 * 60_000L, seen.last())
    }

    @Test fun `a 4xx batch is dropped and the rest still goes`() = runTest {
        val h = Harness(now = t0, statuses = ArrayDeque(listOf(400, 202)))
        val c = h.client(info)
        repeat(150) { c.track("app_launched") }
        c.flush()
        assertEquals(2, h.sent.size)
        assertTrue(h.store.queue.isEmpty())
        assertEquals(0L, h.store.backoffMs)
    }

    @Test fun `5xx, 429 and network errors keep the events and back off`() = runTest {
        val h = Harness(now = t0, statuses = ArrayDeque(listOf(503, null, 429, 202)))
        val c = h.client(info)
        c.track("app_launched")
        c.flush()
        assertEquals(1, h.store.queue.size)
        assertEquals(60_000L, h.store.backoffMs)
        assertEquals(t0 + 60_000L, h.store.retryAt)

        h.now = t0 + 59_000 // still inside the backoff: nothing sent
        c.flush()
        assertEquals(1, h.sent.size)

        h.now = t0 + 60_000
        c.flush() // network error
        assertEquals(120_000L, h.store.backoffMs)
        h.now += 120_000
        c.flush() // 429
        assertEquals(240_000L, h.store.backoffMs)
        assertEquals(1, h.store.queue.size)
        h.now += 240_000
        c.flush() // accepted
        assertTrue(h.store.queue.isEmpty())
        assertEquals(0L, h.store.backoffMs)
        assertEquals(0L, h.store.retryAt)
    }

    @Test fun `a send that throws counts as a network error`() = runTest {
        val store = MemoryStore()
        val c = PulseClient(store, { info }, { error("boom") }, { true }, { true }, now = { t0 })
        c.track("app_launched")
        c.flush()
        assertEquals(1, store.queue.size)
        assertEquals(60_000L, store.backoffMs)
    }

    @Test fun `events queued while sending survive the removal of the sent batch`() {
        val sent = listOf("a", "b")
        assertEquals(listOf("c"), removeSent(listOf("a", "b", "c"), sent))
        // Oldest dropped meanwhile (cap): remove what is left of the batch, keep the rest.
        assertEquals(listOf("c", "d"), removeSent(listOf("b", "c", "d"), sent))
    }
}
