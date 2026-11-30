import Foundation

/// What is in one day: counts, busy and free time, and the lists a day summary shows. Pure; built from the
/// events already loaded. ZenTask tasks (calendar ids starting `zentask:`) appear in `allDay` / `timed` like
/// events (flagged `isTask`) and again in `tasks`; done tasks are listed but never busy.
public struct DaySummary: Sendable {
    public struct Item: Identifiable, Sendable {
        public let event: CalEvent
        public let calendar: CalendarInfo?
        /// The part of the event on this day (timed items are clipped to it; all-day items span the day).
        public let start: Date
        public let end: Date
        /// The event started before this day / ends after it.
        public let continuesBefore: Bool
        public let continuesAfter: Bool
        /// For all-day items: which day of the run this is (1-based) and how many days it has. 1 of 1 otherwise.
        public let dayNumber: Int
        public let dayCount: Int
        public let isTask: Bool

        public var id: String { event.id }
        public var isDone: Bool { event.isDone }
        public var isSpanning: Bool { dayCount > 1 }
    }

    public enum Entry: Sendable {
        case item(Item)
        /// A free gap of at least 30 minutes inside working hours.
        case free(Range<Date>)
    }

    public let day: Int
    /// All-day events and tasks, in start order.
    public let allDay: [Item]
    /// Timed items in start order (longer first), with free gaps between them; no gaps on a day off.
    public let timed: [Entry]
    /// Every ZenTask task of the day (all-day and timed), in start order.
    public let tasks: [Item]
    /// Items per calendar / list, most first, then by title. Calendars missing from the map are left out.
    public let byCalendar: [(calendar: CalendarInfo, count: Int)]
    /// Union of timed, not-done items clipped to the day (overlaps once), in minutes.
    public let busyMinutes: Int
    /// Working time of the day minus busy time inside it; nil on a day off.
    public let freeWorkMinutes: Int?
    /// Calendar events on the day (all-day + timed, tasks excluded).
    public let eventCount: Int
    /// ZenTask tasks on the day (done ones included).
    public let taskCount: Int

    /// Smallest gap shown.
    public static let minGapMinutes = 30

    public static func make(day: Int, events: [CalEvent], calendars: [String: CalendarInfo],
                            workingTime: WorkingTime, isWorkDay: Bool, indexer: DayIndexer) -> DaySummary {
        let range = indexer.dayRange(day)
        var allDay: [Item] = []
        var timedItems: [Item] = []

        for e in events {
            // Same bucketing as EventLayout: an event covers index(of: start) … index(of: end − 1 s).
            let last = e.end > e.start ? e.end.addingTimeInterval(-1) : e.start
            let first = indexer.index(of: e.start), lastDay = indexer.index(of: last)
            guard first <= day, day <= lastDay else { continue }
            let isTask = e.calendarID.hasPrefix(ZenTaskFeed.calendarPrefix)
            let info = calendars[e.calendarID]
            if e.isAllDay {
                allDay.append(Item(event: e, calendar: info, start: range.lowerBound, end: range.upperBound,
                                   continuesBefore: first < day, continuesAfter: lastDay > day,
                                   dayNumber: day - first + 1, dayCount: lastDay - first + 1, isTask: isTask))
            } else {
                let s = max(e.start, range.lowerBound)
                let en = min(max(e.end, e.start), range.upperBound)
                timedItems.append(Item(event: e, calendar: info, start: s, end: max(en, s),
                                       continuesBefore: e.start < range.lowerBound,
                                       continuesAfter: e.end > range.upperBound,
                                       dayNumber: 1, dayCount: 1, isTask: isTask))
            }
        }

        func order(_ a: Item, _ b: Item) -> Bool {
            if a.event.start != b.event.start { return a.event.start < b.event.start }
            if a.event.end != b.event.end { return a.event.end > b.event.end }
            return a.event.id < b.event.id
        }
        allDay.sort(by: order)
        timedItems.sort { a, b in
            if a.start != b.start { return a.start < b.start }
            if a.end != b.end { return a.end > b.end }
            return a.event.id < b.event.id
        }

        // Busy: merge the clipped intervals of open timed items.
        var merged: [Range<Date>] = []
        for i in timedItems where !i.isDone && i.end > i.start {
            if let lastR = merged.last, i.start <= lastR.upperBound {
                if i.end > lastR.upperBound { merged[merged.count - 1] = lastR.lowerBound..<i.end }
            } else {
                merged.append(i.start..<i.end)
            }
        }
        let busy = minutes(merged.reduce(0) { $0 + $1.upperBound.timeIntervalSince($1.lowerBound) })

        // Free time and gaps inside the working window (work days only).
        var entries: [Entry] = timedItems.map { .item($0) }
        var freeWork: Int?
        if isWorkDay {
            let window = workWindow(workingTime, in: range, indexer: indexer)
            var cursor = window.lowerBound
            var gaps: [Range<Date>] = []
            var busyInside: TimeInterval = 0
            for r in merged {
                let lo = max(r.lowerBound, window.lowerBound), hi = min(r.upperBound, window.upperBound)
                guard hi > lo else { continue }
                busyInside += hi.timeIntervalSince(lo)
                if lo > cursor { gaps.append(cursor..<lo) }
                cursor = max(cursor, hi)
            }
            if window.upperBound > cursor { gaps.append(cursor..<window.upperBound) }
            freeWork = max(0, minutes(window.upperBound.timeIntervalSince(window.lowerBound) - busyInside))
            // Gaps show only when an open timed item really overlaps working hours; otherwise the free-time
            // line says it (an empty day, a lone 07:00 call, a done task).
            let busyInWork = merged.contains { $0.lowerBound < window.upperBound && $0.upperBound > window.lowerBound }
            if busyInWork {
                for g in gaps where g.upperBound.timeIntervalSince(g.lowerBound) >= TimeInterval(minGapMinutes * 60) {
                    entries.append(.free(g))
                }
            }
        }
        entries.sort { a, b in
            let (sa, sb) = (a.start, b.start)
            if sa != sb { return sa < sb }
            return a.isItem && !b.isItem
        }

        let tasks = (allDay + timedItems).filter(\.isTask).sorted(by: order)

        var counts: [String: Int] = [:]
        for i in allDay + timedItems { if i.calendar != nil { counts[i.event.calendarID, default: 0] += 1 } }
        let byCalendar = counts.compactMap { id, n in calendars[id].map { (calendar: $0, count: n) } }
            .sorted {
                if $0.count != $1.count { return $0.count > $1.count }
                if $0.calendar.title != $1.calendar.title { return $0.calendar.title < $1.calendar.title }
                return $0.calendar.id < $1.calendar.id
            }

        return DaySummary(day: day, allDay: allDay, timed: entries, tasks: tasks, byCalendar: byCalendar,
                          busyMinutes: busy, freeWorkMinutes: freeWork,
                          eventCount: (allDay + timedItems).filter { !$0.isTask }.count, taskCount: tasks.count)
    }

    private static func minutes(_ seconds: TimeInterval) -> Int { Int((seconds / 60).rounded()) }

    /// Working hours of the day as a date range (clock time via the calendar, so a DST day keeps its real length).
    private static func workWindow(_ w: WorkingTime, in day: Range<Date>, indexer: DayIndexer) -> Range<Date> {
        func at(_ minute: Int) -> Date {
            if minute <= 0 { return day.lowerBound }
            if minute >= 1440 { return day.upperBound }
            return indexer.calendar.date(bySettingHour: minute / 60, minute: minute % 60, second: 0,
                                         of: day.lowerBound) ?? day.lowerBound
        }
        let s = min(max(at(w.start), day.lowerBound), day.upperBound)
        let e = min(max(at(w.end), s), day.upperBound)
        return s..<e
    }
}

private extension DaySummary.Entry {
    var start: Date {
        switch self {
        case .item(let i): return i.start
        case .free(let r): return r.lowerBound
        }
    }
    var isItem: Bool { if case .item = self { return true } else { return false } }
}

// MARK: What the sheet lists where (so nothing shows twice)

extension DaySummary {
    /// "All day": all-day events. All-day tasks are listed under `extraTasks`.
    public var allDayEvents: [Item] { allDay.filter { !$0.isTask } }

    /// "Schedule": timed events and open timed tasks in order, with the free gaps. Done tasks are listed under
    /// `extraTasks` (struck); they never made the day busy.
    public var schedule: [Entry] {
        timed.filter {
            if case .item(let i) = $0 { return !(i.isTask && i.isDone) }
            return true
        }
    }

    /// "Tasks": the day's tasks that the schedule doesn't show, i.e. all-day tasks and done ones.
    public var extraTasks: [Item] { tasks.filter { $0.event.isAllDay || $0.isDone } }

    /// The day has nothing on it at all.
    public var isEmpty: Bool { allDay.isEmpty && timed.allSatisfy { if case .free = $0 { return true } else { return false } } }

    /// Every item of the day once, in the order the sheet lists them (all day, schedule, tasks).
    public var listedItems: [Item] {
        allDayEvents + schedule.compactMap { if case .item(let i) = $0 { return i } else { return nil } } + extraTasks
    }
}

/// "4 h 30 min", "3 h", "45 min".
public enum DurationText {
    public static func format(minutes: Int) -> String {
        let h = minutes / 60, m = minutes % 60
        if h > 0 && m > 0 { return "\(h) h \(m) min" }
        if h > 0 { return "\(h) h" }
        return "\(m) min"
    }
}
