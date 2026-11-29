import Foundation

/// Maps dates to integer day indices. Day 0 is 2001-01-01 in the calendar's time zone.
public struct DayIndexer: Sendable {
    public let calendar: Calendar
    private let epoch: Date
    private let cache = StartCache()

    /// Day starts never change for a given calendar, and layout asks for the same ~400 of them on every
    /// refresh, so they are remembered (shared by copies of the indexer).
    private final class StartCache: @unchecked Sendable {
        private let lock = NSLock()
        private var starts: [Int: Date] = [:]
        func get(_ day: Int) -> Date? { lock.lock(); defer { lock.unlock() }; return starts[day] }
        /// Bounded: cleared when full (a year of layout touches ~400 entries).
        func set(_ day: Int, _ date: Date) {
            lock.lock()
            defer { lock.unlock() }
            if starts.count >= 4096 { starts.removeAll(keepingCapacity: true) }
            starts[day] = date
        }
    }

    public init(calendar: Calendar) {
        self.calendar = calendar
        self.epoch = calendar.date(from: DateComponents(year: 2001, month: 1, day: 1))
            ?? Date(timeIntervalSinceReferenceDate: 0)
    }

    public var firstWeekday: Int { calendar.firstWeekday }

    public func index(of date: Date) -> Int {
        let start = calendar.startOfDay(for: date)
        return calendar.dateComponents([.day], from: epoch, to: start).day ?? 0
    }

    public func startOfDay(_ day: Int) -> Date {
        if let hit = cache.get(day) { return hit }
        let d = calendar.date(byAdding: .day, value: day, to: epoch) ?? epoch
        let start = calendar.startOfDay(for: d)
        cache.set(day, start)
        return start
    }

    public func dayRange(_ day: Int) -> Range<Date> {
        startOfDay(day)..<startOfDay(day + 1)
    }

    public func components(_ day: Int) -> DateComponents {
        calendar.dateComponents([.year, .month, .day, .weekday], from: startOfDay(day))
    }
}
