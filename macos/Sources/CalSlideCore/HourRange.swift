import Foundation

/// The two ends of the hour range, as the handles in the calendar move them.
public enum HourHandle: Sendable, Equatable {
    case start, end
}

/// The hours time-slot mode shows (Settings → General, the handles in the calendar, View → Hour Range):
/// inside 0…24 and at least `minimumHours` long. `sanitized`, `withStart` / `withEnd` and the options keep it
/// so; the memberwise init doesn't check (tests and in-progress values).
public struct HourRange: Equatable, Sendable {
    public let start: Int
    public let end: Int

    public static let all = HourRange(start: 0, end: 24)

    public init(start: Int, end: Int) {
        self.start = start
        self.end = end
    }

    /// The shortest range anything makes (spec goal 16).
    public static let minimumHours = 4

    /// Any stored pair made valid: each clamped to the day, a backwards end moved after the start, then a range
    /// shorter than `minimumHours` grown to it (later end first, earlier start at the end of the day).
    public static func sanitized(start: Int, end: Int) -> HourRange {
        var s = min(max(start, 0), 23)
        var e = min(max(end, 1), 24)
        if e <= s { e = s + 1 }
        if e - s < minimumHours {
            e = min(s + minimumHours, 24)
            s = e - minimumHours
        }
        return HourRange(start: s, end: e)
    }

    /// The "From" choices: every hour at least `minimumHours` before the end.
    public var startOptions: [Int] { Array(0...max(end - Self.minimumHours, 0)) }
    /// The "To" choices: every hour at least `minimumHours` after the start, up to the end of the day.
    public var endOptions: [Int] { Array(min(start + Self.minimumHours, 24)...24) }

    /// A new start; the end moves along when it would come within `minimumHours`.
    public func withStart(_ hour: Int) -> HourRange {
        let s = min(max(hour, 0), 24 - Self.minimumHours)
        return HourRange(start: s, end: max(end, s + Self.minimumHours))
    }

    /// A new end; the start moves along when it would come within `minimumHours`.
    public func withEnd(_ hour: Int) -> HourRange {
        let e = min(max(hour, Self.minimumHours), 24)
        return HourRange(start: min(start, e - Self.minimumHours), end: e)
    }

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

    /// `which` moved by whole `hours`, stopping at the day's edges and `minimumHours` from the other end. A move
    /// that lengthens the range is always allowed inside the day, so a short range is never stuck.
    public func nudged(_ which: HourHandle, by hours: Int) -> HourRange {
        let minimum = Self.minimumHours
        switch which {
        case .start:
            let s = start + hours
            guard s >= 0, s <= end - minimum || s < start else { return self }
            return HourRange(start: s, end: end)
        case .end:
            let e = end + hours
            guard e <= 24, e >= start + minimum || e > end else { return self }
            return HourRange(start: start, end: e)
        }
    }
}
