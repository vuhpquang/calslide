package com.vuhpquang.calslide.data

import android.util.Log
import com.vuhpquang.calslide.core.CalEvent
import com.vuhpquang.calslide.core.CalendarInfo
import com.vuhpquang.calslide.core.DayEvents
import com.vuhpquang.calslide.core.DayIndexer
import com.vuhpquang.calslide.core.EventLayout
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.channels.Channel
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asStateFlow
import kotlinx.coroutines.launch
import java.time.YearMonth
import java.time.ZoneId

/** An immutable picture of the loaded calendars; the canvas draws from the latest one. */
class CalendarData(
    val revision: Int,
    val indexer: DayIndexer,
    val calendars: List<CalendarInfo>,
    val shown: Set<Long>,
    private val months: Map<YearMonth, Month>,
) {
    class Month(val days: Map<Int, DayEvents>, val overlaps: Set<String>, val busy: Map<Int, Float>)

    /** Day lookups run for every column of every frame, so months are flattened once. */
    private val days: Map<Int, DayEvents> = HashMap<Int, DayEvents>().apply { months.values.forEach { putAll(it.days) } }
    private val busy: Map<Int, Float> = HashMap<Int, Float>().apply { months.values.forEach { putAll(it.busy) } }
    private val overlaps: Set<String> = HashSet<String>().apply { months.values.forEach { addAll(it.overlaps) } }

    fun day(day: Int): DayEvents? = days[day]
    fun busyHours(day: Int): Float = busy[day] ?: 0f
    fun overlaps(event: CalEvent): Boolean = event.id in overlaps
    fun isLoaded(day: Int): Boolean = YearMonth.from(indexer.date(day)) in months

    fun allDay(range: IntRange): List<CalEvent> = range.flatMap { days[it]?.allDay.orEmpty() }.distinctBy { it.id }
}

/**
 * Loads calendars month by month in the background, visible days first, then the year the band shows. Old data
 * stays on screen while a change is re-read.
 */
class CalendarStore(private val provider: CalendarProvider, private val prefs: Prefs, scope: CoroutineScope) {
    private val _data = MutableStateFlow(CalendarData(0, DayIndexer(ZoneId.systemDefault()), emptyList(), emptySet(), emptyMap()))
    val data: StateFlow<CalendarData> = _data.asStateFlow()
    private val _ready = MutableStateFlow(false)
    /** The calendar list has been read at least once. */
    val ready: StateFlow<Boolean> = _ready.asStateFlow()

    private val wake = Channel<Unit>(Channel.CONFLATED)
    @Volatile private var wanted: List<YearMonth> = emptyList()
    @Volatile private var reload = true
    @Volatile private var refilter = false
    private var stopObserving: (() -> Unit)? = null

    init {
        scope.launch(Dispatchers.IO) {
            val raw = HashMap<YearMonth, List<CalEvent>>()
            val months = HashMap<YearMonth, CalendarData.Month>()
            var fresh = HashSet<YearMonth>()
            var calendars = emptyList<ProviderCalendar>()
            var indexer = _data.value.indexer
            var revision = 0
            fun publish(shown: Set<Long>) {
                _data.value = CalendarData(++revision, indexer, calendars.map { it.info }, shown, HashMap(months))
            }
            for (signal in wake) {
                try {
                    if (!provider.granted) continue
                    while (true) {
                        if (reload) {
                            reload = false
                            val zone = ZoneId.systemDefault()
                            if (zone != indexer.zone) {
                                indexer = DayIndexer(zone)
                                raw.clear()
                                months.clear()
                            }
                            calendars = provider.calendars()
                            fresh = HashSet()
                            refilter = true
                        }
                        val shown = shown(calendars)
                        if (refilter) {
                            refilter = false
                            raw.forEach { (m, events) -> months[m] = build(m, events, shown, indexer) }
                            publish(shown)
                            _ready.value = true
                        }
                        val next = wanted.firstOrNull { it !in fresh } ?: break
                        val from = indexer.startOfDay(indexer.index(next.atDay(1)))
                        val to = indexer.startOfDay(indexer.index(next.plusMonths(1).atDay(1)))
                        val events = provider.instances(from, to, indexer)
                        fresh.add(next)
                        raw[next] = events
                        months[next] = build(next, events, shown, indexer)
                        publish(shown)
                    }
                } catch (e: SecurityException) {
                    Log.w("CalSlide", "calendar access withdrawn while reading", e)
                } catch (e: RuntimeException) {
                    // A provider that is busy or restarting: keep what is on screen, the next change retries.
                    Log.w("CalSlide", "calendar read failed", e)
                }
            }
        }
    }

    private fun shown(calendars: List<ProviderCalendar>) =
        calendars.filter { prefs.calendarChoices[it.info.id] ?: it.visibleInAndroid }.map { it.info.id }.toSet()

    /** Just [days], read now on the calling thread: the widget is drawn while the app isn't running. */
    fun peek(days: IntRange): CalendarData {
        val indexer = DayIndexer(ZoneId.systemDefault())
        val calendars = provider.calendars()
        val shown = shown(calendars)
        val events = provider.instances(indexer.startOfDay(days.first), indexer.startOfDay(days.last + 1), indexer).filter { it.calendarId in shown }
        val read = CalendarData.Month(EventLayout.bucket(events, days, indexer), EventLayout.overlapping(events), emptyMap())
        return CalendarData(0, indexer, calendars.map { it.info }, shown, mapOf(YearMonth.from(indexer.date(days.first)) to read))
    }

    private fun build(month: YearMonth, events: List<CalEvent>, shown: Set<Long>, indexer: DayIndexer): CalendarData.Month {
        val visible = events.filter { it.calendarId in shown }
        val first = indexer.index(month.atDay(1))
        val days = EventLayout.bucket(visible, first until first + month.lengthOfMonth(), indexer)
        return CalendarData.Month(days, EventLayout.overlapping(visible), days.mapValues { EventLayout.busyHours(it.value, indexer) })
    }

    /** The days on screen; loads their months, one either side, then the rest of the band's year. */
    fun want(days: IntRange, bandYear: Int) {
        val ix = _data.value.indexer
        val a = YearMonth.from(ix.date(days.first))
        val b = YearMonth.from(ix.date(days.last))
        val visible = generateSequence(a) { it.plusMonths(1) }.takeWhile { it <= b }.toList()
        val list = (visible + a.minusMonths(1) + b.plusMonths(1) + (1..12).map { YearMonth.of(bandYear, it) }).distinct()
        if (list == wanted) return
        wanted = list
        wake.trySend(Unit)
    }

    /** Something changed in Android's calendars, the time zone or the permission: read again. */
    fun refresh() {
        reload = true
        wake.trySend(Unit)
    }

    /** Calendar changes arrive in bursts during a sync; the conflated channel folds them together. */
    fun observe() {
        if (stopObserving == null && provider.granted) stopObserving = provider.observe { refresh() }
    }

    fun setShown(ids: Collection<Long>, shown: Boolean) {
        prefs.calendarChoices = prefs.calendarChoices + ids.map { it to shown }
        refilter = true
        wake.trySend(Unit)
    }

    val zoneChanged: Boolean get() = ZoneId.systemDefault() != _data.value.indexer.zone
}
