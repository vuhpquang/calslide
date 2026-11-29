import Foundation

/// The two ends of the hour range, as the handles in the calendar move them.
public enum HourHandle: Sendable, Equatable {
    case start, end
}

/// The hours time-slot mode shows (Settings → General): `start` < `end`, both inside 0…24.
public struct HourRange: Equatable, Sendable {
    public let start: Int
    public let end: Int

    public static let all = HourRange(start: 0, end: 24)

    public init(start: Int, end: Int) {
        self.start = start
        self.end = end
    }

    /// Any stored pair made valid: each clamped to the day, then the end kept after the start.
    public static func sanitized(start: Int, end: Int) -> HourRange {
        let s = min(max(start, 0), 23)
        let e = min(max(end, 1), 24)
        return e > s ? HourRange(start: s, end: e) : HourRange(start: s, end: s + 1)
    }

    /// The "From" choices: every hour before the end.
    public var startOptions: [Int] { Array(0..<end) }
    /// The "To" choices: every hour after the start, up to the end of the day.
    public var endOptions: [Int] { Array((start + 1)...24) }

    /// A new start; the end moves along when it would no longer be after it.
    public func withStart(_ hour: Int) -> HourRange {
        let s = min(max(hour, 0), 23)
        return HourRange(start: s, end: max(end, s + 1))
    }

    /// A new end; the start moves along when it would no longer be before it.
    public func withEnd(_ hour: Int) -> HourRange {
        let e = min(max(hour, 1), 24)
        return HourRange(start: min(start, e - 1), end: e)
    }

    /// The shortest range the handles and the Hour Range menu make.
    public static let minimumHours = 4

    /// `which` moved to `hour` (rounded to a whole hour), clamped to the day and kept `minimumHours` from the
    /// other end. A range already shorter than that (Settings allows one) grows to it.
    public func moving(_ which: HourHandle, toHour hour: Double) -> HourRange {
        let h = Int(hour.rounded())
        let minimum = Self.minimumHours
        switch which {
        case .start:
            // The latest start: `minimum` before the end, or where it is when the range is already short.
            let latest = max(end, min(start + minimum, 24)) - minimum
            let s = min(max(h, 0), latest)
            return HourRange(start: s, end: max(end, s + minimum))
        case .end:
            let earliest = min(start, max(end - minimum, 0)) + minimum
            let e = max(min(h, 24), earliest)
            return HourRange(start: min(start, e - minimum), end: e)
        }
    }

    /// Whether `which` can move by `hours` without leaving the day or coming within `minimumHours` of the other end.
    public func canNudge(_ which: HourHandle, by hours: Int) -> Bool {
        nudged(which, by: hours) != self
    }

    /// `which` moved by whole `hours`, stopping at the day's edges and `minimumHours` from the other end.
    public func nudged(_ which: HourHandle, by hours: Int) -> HourRange {
        let minimum = Self.minimumHours
        switch which {
        case .start:
            let s = start + hours
            guard s >= 0, s <= end - minimum else { return self }
            return HourRange(start: s, end: end)
        case .end:
            let e = end + hours
            guard e <= 24, e >= start + minimum else { return self }
            return HourRange(start: start, end: e)
        }
    }
}
