import Foundation

/// The owner's working time: which weekdays count as work days and the hours worked on them. Days off are
/// the other weekdays; on a work day the hours outside `start…end` are "off hours". Weekdays are Calendar's
/// (1 = Sunday … 7 = Saturday); times are minutes since midnight in 30-minute steps.
public struct WorkingTime: Equatable, Sendable {
    public let days: Set<Int>
    public let start: Int
    public let end: Int

    /// Monday to Friday, 09:00–18:00.
    public static let standard = WorkingTime(days: [2, 3, 4, 5, 6], start: 540, end: 1080)

    /// The step start and end move in.
    public static let step = 30

    public init(days: Set<Int>, start: Int, end: Int) {
        self.days = days
        self.start = start
        self.end = end
    }

    /// Any stored values made valid: weekdays outside 1…7 dropped (an empty set is allowed: every day is a
    /// day off); hours rounded down to 30 minutes; a range outside the day, backwards or empty falls back to
    /// the standard hours.
    public static func sanitized(days: Set<Int>, start: Int, end: Int) -> WorkingTime {
        let kept = days.filter { (1...7).contains($0) }
        guard start >= 0, end <= 1440 else { return WorkingTime(days: kept, start: standard.start, end: standard.end) }
        let s = start / step * step, e = end / step * step
        guard e > s else { return WorkingTime(days: kept, start: standard.start, end: standard.end) }
        return WorkingTime(days: kept, start: s, end: e)
    }

    public func isWorkDay(weekday: Int) -> Bool { days.contains(weekday) }

    /// The minutes inside `visible` hours that fall outside working time, in order (up to two ranges).
    public func offHourRanges(visible: HourRange) -> [Range<Int>] {
        let lo = visible.start * 60, hi = visible.end * 60
        var out: [Range<Int>] = []
        if lo < min(start, hi) { out.append(lo..<min(start, hi)) }
        if max(end, lo) < hi { out.append(max(end, lo)..<hi) }
        return out
    }
}
