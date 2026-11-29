import Foundation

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
}
