// Data/CalendarStore.swift — the app's view of the calendars: access, the calendar list, and events
// cached by whole month. Views ask for days; the store fetches the months around them once and buckets
// them per day. Read-only: it never writes back to the source.
import CalSlideCore
import Foundation
import Observation

@MainActor
@Observable
final class CalendarStore {
    private struct Month: Hashable, Comparable {
        let year: Int
        let month: Int
        var next: Month { month == 12 ? Month(year: year + 1, month: 1) : Month(year: year, month: month + 1) }
        var ordinal: Int { year * 12 + month - 1 }
        static func < (a: Month, b: Month) -> Bool { (a.year, a.month) < (b.year, b.month) }
    }

    @ObservationIgnored private let source: EventSource
    @ObservationIgnored let indexer: DayIndexer
    @ObservationIgnored let prefs: Prefs

    private(set) var calendars: [CalendarInfo] = []
    private(set) var access: CalendarAccess
    /// Bumps whenever loaded events, calendars, access or hidden calendars change; the canvas redraws on it.
    private(set) var revision = 0
    /// The event whose details are open. Cleared when a refetch shows it is gone or its calendar is hidden.
    var selectedEventID: String?

    /// Events per month, as fetched (every calendar; hidden ones are filtered when bucketing).
    @ObservationIgnored private var months: [Month: [CalEvent]] = [:]
    /// Months queued or being fetched right now; never fetched twice at once.
    @ObservationIgnored private var loading: Set<Month> = []
    /// Months queued for the loader and not started yet (a subset of `loading`).
    @ObservationIgnored private var pending: Set<Month> = []
    /// Whether the loader task is draining `pending`.
    @ObservationIgnored private var loaderRunning = false
    /// The months of the latest visible days, and of those days widened by the padding: the loader takes
    /// visible months first, then padding, then anything else (the year band), nearest first.
    @ObservationIgnored private var visibleMonths: ClosedRange<Month>?
    @ObservationIgnored private var paddedMonths: ClosedRange<Month>?
    /// Every month a view asked for, so they can load once access is granted.
    @ObservationIgnored private var wanted: Set<Month> = []
    /// Bumped by a source change: fetches started before it drop their results.
    @ObservationIgnored private var generation = 0
    @ObservationIgnored private var buckets: [Month: [Int: DayEvents]] = [:]
    @ObservationIgnored private var bucketsHidden: Set<String> = []
    @ObservationIgnored private var appliedHidden: Set<String>
    @ObservationIgnored private var colors: [String: RGBA] = [:]
    @ObservationIgnored private var tasks: [Int: Task<Void, Never>] = [:]
    @ObservationIgnored private var nextTaskID = 0

    init(source: EventSource, indexer: DayIndexer, prefs: Prefs) {
        self.source = source
        self.indexer = indexer
        self.prefs = prefs
        access = source.access
        appliedHidden = prefs.hiddenCalendars
        bucketsHidden = prefs.hiddenCalendars
        reloadCalendars()
        source.onChange = { [weak self] in self?.sourceChanged() }
        (source as? CombinedSource)?.onTasksChange = { [weak self] in self?.tasksChanged() }
        observeHidden()
    }

    // MARK: Access

    func requestAccess() async {
        _ = await source.requestAccess()
        if source.access != access { sourceChanged() }
    }

    // MARK: Loading

    /// Loads the whole months covering `days` widened by `days.count` on each side, skipping months that
    /// are loaded or already being fetched. The months of `days` themselves load first.
    func ensureLoaded(days: ClosedRange<Int>) {
        let pad = days.count
        visibleMonths = monthKey(days.lowerBound)...monthKey(days.upperBound)
        paddedMonths = monthKey(days.lowerBound - pad)...monthKey(days.upperBound + pad)
        load(monthKeys(from: days.lowerBound - pad, to: days.upperBound + pad))
    }

    /// All twelve months of `year` (the overview band).
    func ensureYearLoaded(_ year: Int) {
        load((1...12).map { Month(year: year, month: $0) })
    }

    /// Waits until every fetch started so far (and any it chains) has finished.
    func waitForLoads() async {
        while let task = tasks.values.first { await task.value }
    }

    private func load(_ keys: [Month]) {
        wanted.formUnion(keys)
        guard access == .granted else { return }
        enqueue(keys)
    }

    /// Queues the months that are neither loaded nor being fetched, and starts the loader if it is idle.
    private func enqueue(_ keys: some Sequence<Month>) {
        let missing = keys.filter { months[$0] == nil && !loading.contains($0) }
        guard !missing.isEmpty else { return }
        loading.formUnion(missing)
        pending.formUnion(missing)
        guard !loaderRunning else { return }
        loaderRunning = true
        track { [weak self] in await self?.drainPending() }
    }

    /// Fetches queued months one at a time, most wanted first (re-ranked each time, so scrolling during a
    /// long load jumps the queue), and shows each as soon as it lands.
    private func drainPending() async {
        while access == .granted, let key = pending.min(by: { rank($0) < rank($1) }) {
            pending.remove(key)
            let gen = generation
            let fetched = await source.events(in: dateRange(of: key))
            let events = withCurrentTasks(fetched, key)
            guard gen == generation else {
                // The source changed while this was in flight: fetch it again, unless access went away.
                if loading.contains(key) { pending.insert(key) }
                continue
            }
            months[key] = events
            buckets[key] = nil
            loading.remove(key)
            revision += 1
        }
        loaderRunning = false
    }

    /// Visible months first, then the padding, then the rest; nearest to the visible months first.
    private func rank(_ key: Month) -> (Int, Int, Int) {
        let tier = visibleMonths?.contains(key) == true ? 0 : paddedMonths?.contains(key) == true ? 1 : 2
        var distance = 0
        if let v = visibleMonths {
            if key < v.lowerBound { distance = v.lowerBound.ordinal - key.ordinal }
            if key > v.upperBound { distance = key.ordinal - v.upperBound.ordinal }
        }
        return (tier, distance, key.ordinal)
    }

    /// EventKit (or a stub) said something changed: reload calendars and access. Newly granted: queue
    /// every month a view asked for. Already granted: refetch every loaded month, swap them in together,
    /// then drop a selection that no longer exists (queued months keep loading through the loader).
    private func sourceChanged() {
        let wasGranted = access == .granted
        access = source.access
        reloadCalendars()
        generation += 1
        revision += 1
        guard access == .granted else {
            months = [:]
            loading = []
            pending = []
            buckets = [:]
            selectedEventID = nil
            return
        }
        if !wasGranted { enqueue(wanted) }
        let keys = months.keys.sorted()
        guard !keys.isEmpty else { return }
        loading.formUnion(keys)
        let gen = generation
        track { [weak self] in
            var fresh: [Month: [CalEvent]] = [:]
            for key in keys {
                guard let self else { return }
                let events = await self.source.events(in: self.dateRange(of: key))
                guard gen == self.generation else { return }  // a newer change refetches these
                fresh[key] = events
            }
            guard let self else { return }
            for (key, events) in fresh {
                self.months[key] = self.withCurrentTasks(events, key)
                self.buckets[key] = nil
            }
            self.loading.subtract(keys)
            self.validateSelection()
            self.revision += 1
        }
    }

    /// The time zone or locale changed (`DayIndexer.update`): every month was bucketed and fetched in the old
    /// zone's terms. Drop them all and fetch again what the views asked for.
    func calendarChanged() {
        generation += 1
        months = [:]
        buckets = [:]
        loading = []
        pending = []
        validateSelection()
        revision += 1
        if access == .granted { enqueue(wanted) }
    }

    /// `events` with the ZenTask part as it is now (the feed or the setting may have changed while the fetch
    /// was in flight), so a month never lands with stale or unwanted tasks.
    private func withCurrentTasks(_ events: [CalEvent], _ key: Month) -> [CalEvent] {
        guard let combined = source as? CombinedSource else { return events }
        return events.filter { !$0.calendarID.hasPrefix(ZenTaskFeed.calendarPrefix) }
            + combined.taskEvents(in: dateRange(of: key))
    }

    /// Only ZenTask's tasks changed (the feed or the setting): swap them in every loaded month, no EventKit
    /// refetch. The calendar list changes too (the feed's lists).
    private func tasksChanged() {
        guard access == .granted, let combined = source as? CombinedSource else {
            sourceChanged()
            return
        }
        reloadCalendars()
        for (key, events) in months {
            let base = events.filter { !$0.calendarID.hasPrefix(ZenTaskFeed.calendarPrefix) }
            months[key] = base + combined.taskEvents(in: dateRange(of: key))
        }
        buckets = [:]
        validateSelection()
        revision += 1
    }

    private func track(_ work: @escaping @MainActor () async -> Void) {
        let id = nextTaskID
        nextTaskID += 1
        tasks[id] = Task { [weak self] in
            await work()
            self?.tasks[id] = nil
        }
    }

    private func reloadCalendars() {
        calendars = access == .granted ? source.calendars() : []
        colors = Dictionary(calendars.map { ($0.id, $0.color) }, uniquingKeysWith: { a, _ in a })
    }

    // MARK: Hidden calendars

    /// Shows or hides a calendar (saved in `prefs.hiddenCalendars`).
    func setCalendar(_ id: String, hidden: Bool) {
        Usage.opened(.calendarFilter)
        if hidden {
            prefs.hiddenCalendars.insert(id)
        } else {
            prefs.hiddenCalendars.subtract([id])
        }
        applyHidden()
    }

    /// Shows or hides several calendars at once (a whole account in the sidebar).
    func setCalendars(_ ids: [String], hidden: Bool) {
        Usage.opened(.calendarFilter)
        if hidden {
            prefs.hiddenCalendars.formUnion(ids)
        } else {
            prefs.hiddenCalendars.subtract(ids)
        }
        applyHidden()
    }

    /// Picks up hidden-calendar changes made straight on `prefs` (e.g. by Settings).
    private func observeHidden() {
        withObservationTracking {
            _ = prefs.hiddenCalendars
        } onChange: { [weak self] in
            Task { @MainActor [weak self] in
                self?.applyHidden()
                self?.observeHidden()
            }
        }
    }

    private func applyHidden() {
        guard prefs.hiddenCalendars != appliedHidden else { return }
        appliedHidden = prefs.hiddenCalendars
        buckets = [:]
        bucketsHidden = appliedHidden
        validateSelection()
        revision += 1
    }

    private func validateSelection() {
        guard let id = selectedEventID else { return }
        if let e = event(id), !prefs.hiddenCalendars.contains(e.calendarID) { return }
        selectedEventID = nil
    }

    // MARK: Reading

    /// A loaded event by occurrence id, from any month (hidden calendars included).
    func event(_ id: String) -> CalEvent? {
        for list in months.values {
            if let e = list.first(where: { $0.id == id }) { return e }
        }
        return nil
    }

    /// Whether `day`'s month has been fetched (an empty `dayEvents` before that means "not yet", not "nothing").
    func isLoaded(_ day: Int) -> Bool {
        _ = revision
        return access == .granted && months[monthKey(day)] != nil
    }

    /// The visible (not hidden) events of `day`; empty until its month is loaded.
    func dayEvents(_ day: Int) -> DayEvents {
        _ = revision  // observers of a day's events redraw when it bumps
        let key = monthKey(day)
        guard access == .granted, let list = months[key] else { return DayEvents(day: day, allDay: [], timed: []) }
        let hidden = prefs.hiddenCalendars
        if hidden != bucketsHidden {
            buckets = [:]
            bucketsHidden = hidden
        }
        let bucketed: [Int: DayEvents]
        if let cached = buckets[key] {
            bucketed = cached
        } else {
            let visible = hidden.isEmpty ? list : list.filter { !hidden.contains($0.calendarID) }
            bucketed = EventLayout.bucket(visible, days: dayIndices(of: key), indexer: indexer)
            buckets[key] = bucketed
        }
        return bucketed[day] ?? DayEvents(day: day, allDay: [], timed: [])
    }

    /// Hours of `day` covered by visible timed events, overlaps counted once, clipped to the day. Done tasks
    /// (ZenTask) don't count: the year band shows what is still ahead or was a real appointment.
    func busyHours(_ day: Int) -> Double {
        let range = indexer.dayRange(day)
        var total = 0.0
        var current: Range<Date>?
        for e in dayEvents(day).timed where !e.isDone {  // sorted by start, so clipped starts are ordered too
            let s = max(e.start, range.lowerBound), end = min(e.end, range.upperBound)
            guard end > s else { continue }
            if let c = current, s <= c.upperBound {
                current = c.lowerBound..<max(c.upperBound, end)
            } else {
                if let c = current { total += c.upperBound.timeIntervalSince(c.lowerBound) }
                current = s..<end
            }
        }
        if let c = current { total += c.upperBound.timeIntervalSince(c.lowerBound) }
        return total / 3600
    }

    /// The calendar colour of the day's first visible all-day event (by start, then title), nil if none.
    func allDayColor(_ day: Int) -> RGBA? {
        let first = dayEvents(day).allDay.filter { !$0.isDone }.min { ($0.start, $0.title) < ($1.start, $1.title) }
        return first.flatMap { colors[$0.calendarID] }
    }

    // MARK: Months

    private func monthKey(_ day: Int) -> Month {
        let c = indexer.components(day)
        return Month(year: c.year ?? 2001, month: c.month ?? 1)
    }

    private func monthKeys(from first: Int, to last: Int) -> [Month] {
        var key = monthKey(first)
        let end = monthKey(last)
        var keys: [Month] = []
        while key <= end {
            keys.append(key)
            key = key.next
        }
        return keys
    }

    private func firstDate(of key: Month) -> Date {
        indexer.calendar.date(from: DateComponents(year: key.year, month: key.month, day: 1))
            ?? indexer.startOfDay(0)
    }

    private func dateRange(of key: Month) -> Range<Date> {
        firstDate(of: key)..<firstDate(of: key.next)
    }

    private func dayIndices(of key: Month) -> ClosedRange<Int> {
        indexer.index(of: firstDate(of: key))...(indexer.index(of: firstDate(of: key.next)) - 1)
    }
}
