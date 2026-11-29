import Foundation

/// Maps dates to integer day indices. Day 0 is 2001-01-01 in the calendar's time zone.
public struct DayIndexer: Sendable {
    public let calendar: Calendar
    private let epoch: Date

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
        let d = calendar.date(byAdding: .day, value: day, to: epoch) ?? epoch
        return calendar.startOfDay(for: d)
    }

    public func dayRange(_ day: Int) -> Range<Date> {
        startOfDay(day)..<startOfDay(day + 1)
    }

    public func components(_ day: Int) -> DateComponents {
        calendar.dateComponents([.year, .month, .day, .weekday], from: startOfDay(day))
    }
}
