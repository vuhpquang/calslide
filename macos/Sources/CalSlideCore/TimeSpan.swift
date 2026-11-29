import Foundation

/// The visible window of the timeline, in fractional day indices.
public struct TimeSpan: Codable, Equatable, Sendable {
    public var start: Double
    public var dayCount: Double

    public static let minDays = 7.0
    public static let maxDays = 366.0

    public init(start: Double, dayCount: Double) {
        self.start = start
        self.dayCount = dayCount
    }

    public var end: Double { start + dayCount }

    /// Days touched by the span, at least one.
    public var visibleDays: ClosedRange<Int> {
        let first = Int(start.rounded(.down))
        let last = max(first, Int(end.rounded(.up)) - 1)
        return first...last
    }

    public func zoomed(by factor: Double, anchor rawAnchor: Double) -> TimeSpan {
        let anchor = min(max(rawAnchor, 0), 1)
        let newCount = min(max(dayCount * factor, Self.minDays), Self.maxDays)
        let anchorDate = start + anchor * dayCount
        return TimeSpan(start: anchorDate - anchor * newCount, dayCount: newCount)
    }

    public func panned(byDays days: Double) -> TimeSpan {
        TimeSpan(start: start + days, dayCount: dayCount)
    }

    public func paged(_ direction: Int) -> TimeSpan {
        panned(byDays: Double(direction) * dayCount)
    }

    public func centered(on day: Int) -> TimeSpan {
        TimeSpan(start: Double(day) + 0.5 - dayCount / 2, dayCount: dayCount)
    }

    public static func month(containing day: Int, indexer: DayIndexer) -> TimeSpan {
        let cal = indexer.calendar
        let date = indexer.startOfDay(day)
        guard let first = cal.dateInterval(of: .month, for: date)?.start,
              let range = cal.range(of: .day, in: .month, for: date) else {
            return TimeSpan(start: Double(day), dayCount: 30)
        }
        return TimeSpan(start: Double(indexer.index(of: first)), dayCount: Double(range.count))
    }
}
