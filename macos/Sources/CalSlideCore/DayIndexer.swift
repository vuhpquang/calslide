import Foundation

/// Maps dates to integer day indices. Day 0 is 2001-01-01 in the calendar's time zone.
///
/// Copies share one state: `update(calendar:)` (a time-zone or locale change while the app runs) changes the
/// calendar for every holder at once and bumps `generation`, so anything that cached day-derived values
/// (headers, formatters, highlight lookups) can tell it must rebuild.
public struct DayIndexer: Sendable {
    private let state: State

    /// The calendar, its epoch, and the day starts made from them. Day starts never change for a given calendar,
    /// and layout asks for the same ~400 of them on every refresh, so they are remembered; the whole cache goes
    /// when the calendar does.
    private final class State: @unchecked Sendable {
        private let lock = NSLock()
        private var calendar: Calendar
        private var epoch: Date
        private var starts: [Int: Date] = [:]
        private var generation = 0

        init(_ calendar: Calendar) {
            self.calendar = calendar
            epoch = Self.epoch(of: calendar)
        }

        private static func epoch(of calendar: Calendar) -> Date {
            calendar.date(from: DateComponents(year: 2001, month: 1, day: 1)) ?? Date(timeIntervalSinceReferenceDate: 0)
        }

        var current: (calendar: Calendar, epoch: Date) {
            lock.lock(); defer { lock.unlock() }
            return (calendar, epoch)
        }

        var gen: Int { lock.lock(); defer { lock.unlock() }; return generation }

        func update(_ new: Calendar) {
            lock.lock(); defer { lock.unlock() }
            calendar = new
            epoch = Self.epoch(of: new)
            starts.removeAll()
            generation += 1
        }

        func start(_ day: Int) -> Date {
            lock.lock()
            if let hit = starts[day] { lock.unlock(); return hit }
            let cal = calendar, epoch = epoch
            lock.unlock()
            let d = cal.date(byAdding: .day, value: day, to: epoch) ?? epoch
            let start = cal.startOfDay(for: d)
            lock.lock(); defer { lock.unlock() }
            // Bounded: cleared when full (a year of layout touches ~400 entries). A calendar swapped in
            // meanwhile would make `start` stale for a moment; callers rebuild on `generation` anyway.
            if starts.count >= 4096 { starts.removeAll(keepingCapacity: true) }
            if calendar == cal { starts[day] = start }
            return start
        }
    }

    public init(calendar: Calendar) {
        state = State(calendar)
    }

    public var calendar: Calendar { state.current.calendar }

    /// Bumps whenever `update(calendar:)` runs.
    public var generation: Int { state.gen }

    /// Switches every copy of this indexer to `calendar` (a changed time zone or locale).
    public func update(calendar: Calendar) { state.update(calendar) }

    public var firstWeekday: Int { calendar.firstWeekday }

    public func index(of date: Date) -> Int {
        let (calendar, epoch) = state.current
        let start = calendar.startOfDay(for: date)
        return calendar.dateComponents([.day], from: epoch, to: start).day ?? 0
    }

    public func startOfDay(_ day: Int) -> Date { state.start(day) }

    public func dayRange(_ day: Int) -> Range<Date> {
        startOfDay(day)..<startOfDay(day + 1)
    }

    public func components(_ day: Int) -> DateComponents {
        calendar.dateComponents([.year, .month, .day, .weekday], from: startOfDay(day))
    }
}
