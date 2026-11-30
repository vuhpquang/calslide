import Foundation

/// A calendar date (year, month, day) with no time and no zone, stored as `yyyy-MM-dd`. Highlights use it so
/// they keep covering the same dates when the time zone or a DST rule changes. Always Gregorian.
public struct CalendarDate: Hashable, Comparable, Sendable, Codable {
    public let year: Int
    public let month: Int
    public let day: Int

    private static let utc: Calendar = {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = TimeZone(identifier: "UTC")!
        return c
    }()

    /// nil when the numbers aren't a real date.
    public init?(year: Int, month: Int, day: Int) {
        guard (1...9999).contains(year),
              let d = Self.utc.date(from: DateComponents(year: year, month: month, day: day, hour: 12)) else { return nil }
        let c = Self.utc.dateComponents([.year, .month, .day], from: d)
        guard c.year == year, c.month == month, c.day == day else { return nil }
        self.year = year
        self.month = month
        self.day = day
    }

    /// `yyyy-MM-dd` exactly (zero-padded); anything else is nil.
    public init?(string: String) {
        let parts = string.split(separator: "-", omittingEmptySubsequences: false)
        guard parts.count == 3, parts[0].count == 4, parts[1].count == 2, parts[2].count == 2,
              let y = Int(parts[0]), let m = Int(parts[1]), let d = Int(parts[2]) else { return nil }
        self.init(year: y, month: m, day: d)
    }

    /// The date of day index `day` in the indexer's zone.
    public init(day index: Int, indexer: DayIndexer) {
        let c = Self.gregorian(indexer).dateComponents([.year, .month, .day], from: indexer.startOfDay(index))
        self.year = c.year ?? 2001
        self.month = c.month ?? 1
        self.day = c.day ?? 1
    }

    public var string: String { String(format: "%04d-%02d-%02d", year, month, day) }

    public static func < (a: CalendarDate, b: CalendarDate) -> Bool {
        (a.year, a.month, a.day) < (b.year, b.month, b.day)
    }

    /// Clamped to years 1…9999.
    public func adding(days n: Int) -> CalendarDate {
        let d = Self.utc.date(from: DateComponents(year: year, month: month, day: day, hour: 12))!
        guard let r = Self.utc.date(byAdding: .day, value: n, to: d) else { return self }
        let c = Self.utc.dateComponents([.year, .month, .day], from: r)
        return CalendarDate(year: c.year ?? year, month: c.month ?? month, day: c.day ?? day) ?? self
    }

    /// Whole days from self to `other` (negative when `other` is earlier).
    public func days(until other: CalendarDate) -> Int {
        let a = Self.utc.date(from: DateComponents(year: year, month: month, day: day, hour: 12))!
        let b = Self.utc.date(from: DateComponents(year: other.year, month: other.month, day: other.day, hour: 12))!
        return Self.utc.dateComponents([.day], from: a, to: b).day ?? 0
    }

    /// The indexer's day index of this date (the indexer's zone decides where the day starts).
    public func dayIndex(indexer: DayIndexer) -> Int {
        // Noon exists on every day in every zone, unlike midnight on a DST-at-midnight day.
        let date = Self.gregorian(indexer).date(from: DateComponents(year: year, month: month, day: day, hour: 12))
        return indexer.index(of: date ?? indexer.startOfDay(0))
    }

    /// Noon of this date in the indexer's zone (for date pickers and anything that needs an instant).
    public func date(indexer: DayIndexer) -> Date {
        Self.gregorian(indexer).date(from: DateComponents(year: year, month: month, day: day, hour: 12))
            ?? indexer.startOfDay(0)
    }

    /// The date `date` falls on in the indexer's zone.
    public init(date: Date, indexer: DayIndexer) {
        self.init(day: indexer.index(of: date), indexer: indexer)
    }

    private static func gregorian(_ indexer: DayIndexer) -> Calendar {
        zoneCalendars.get(indexer.calendar.timeZone)
    }

    /// One Gregorian calendar per time zone (building a Calendar per call was the hot spot).
    private static let zoneCalendars = ZoneCalendars()
    private final class ZoneCalendars: @unchecked Sendable {
        private let lock = NSLock()
        private var cache: [String: Calendar] = [:]
        func get(_ tz: TimeZone) -> Calendar {
            lock.lock(); defer { lock.unlock() }
            if let c = cache[tz.identifier] { return c }
            var c = Calendar(identifier: .gregorian)
            c.timeZone = tz
            cache[tz.identifier] = c
            return c
        }
    }

    public init(from decoder: Decoder) throws {
        let s = try decoder.singleValueContainer().decode(String.self)
        guard let d = CalendarDate(string: s) else {
            throw DecodingError.dataCorrupted(.init(codingPath: decoder.codingPath, debugDescription: "Bad date \(s)"))
        }
        self = d
    }

    public func encode(to encoder: Encoder) throws {
        var c = encoder.singleValueContainer()
        try c.encode(string)
    }
}

/// Preset colours of a highlight; the raw values are a file format and are never renamed.
public enum HighlightColor: String, CaseIterable, Sendable, Codable {
    case red, orange, yellow, green, teal, blue, purple, pink, gray

    /// An unknown value (from a newer version) reads as gray.
    public init(from decoder: Decoder) throws {
        let raw = try decoder.singleValueContainer().decode(String.self)
        self = HighlightColor(rawValue: raw) ?? .gray
    }
}

/// A user-made highlighted day or range (inclusive). CalSlide's own data; never written to a calendar.
public struct Highlight: Codable, Identifiable, Hashable, Sendable {
    public static let maxDays = 366

    public var id: UUID
    public var label: String
    public var color: HighlightColor
    public var start: CalendarDate
    public var end: CalendarDate

    public init(id: UUID = UUID(), label: String, color: HighlightColor, start: CalendarDate, end: CalendarDate) {
        self.id = id
        self.label = label
        self.color = color
        self.start = start
        self.end = end
    }

    private enum CodingKeys: String, CodingKey { case id, label, color, start, end }

    /// A missing label reads as empty and a missing id gets a fresh one; unknown keys are ignored.
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decodeIfPresent(UUID.self, forKey: .id) ?? UUID()
        label = try c.decodeIfPresent(String.self, forKey: .label) ?? ""
        color = try c.decodeIfPresent(HighlightColor.self, forKey: .color) ?? .gray
        start = try c.decode(CalendarDate.self, forKey: .start)
        end = try c.decode(CalendarDate.self, forKey: .end)
    }

    /// Number of days covered (after `sanitized()`, 1…366).
    public var dayCount: Int { start.days(until: end) + 1 }

    /// Trimmed label, start ≤ end (a reversed range is swapped), at most 366 days (the end is pulled in).
    public func sanitized() -> Highlight {
        var h = self
        h.label = label.trimmingCharacters(in: .whitespacesAndNewlines)
        if h.end < h.start { swap(&h.start, &h.end) }
        if h.dayCount > Self.maxDays { h.end = h.start.adding(days: Self.maxDays - 1) }
        return h
    }

    /// The covered day indices. Compute once per layout pass, not per day.
    public func dayRange(indexer: DayIndexer) -> ClosedRange<Int> {
        let a = start.dayIndex(indexer: indexer), b = end.dayIndex(indexer: indexer)
        return a...max(a, b)
    }

    public func covers(day: Int, indexer: DayIndexer) -> Bool {
        dayRange(indexer: indexer).contains(day)
    }
}

public enum Highlights {
    /// The highlights covering `day`, in their stored (creation) order.
    public static func covering(day: Int, in highlights: [Highlight], indexer: DayIndexer) -> [Highlight] {
        highlights.filter { $0.covers(day: day, indexer: indexer) }
    }

    public static func sanitized(_ highlights: [Highlight]) -> [Highlight] { highlights.map { $0.sanitized() } }

    /// Reads a stored JSON array, skipping entries that can't be read; anything unreadable gives `[]`.
    /// The result is sanitized (reversed ranges swapped, long ones cut).
    public static func decode(_ data: Data) -> [Highlight] {
        guard let items = try? JSONDecoder().decode([Lossy].self, from: data) else { return [] }
        return items.compactMap(\.value).map { $0.sanitized() }
    }

    public static func encode(_ highlights: [Highlight]) -> Data {
        (try? JSONEncoder().encode(highlights)) ?? Data("[]".utf8)
    }

    private struct Lossy: Decodable {
        let value: Highlight?
        init(from decoder: Decoder) throws { value = try? Highlight(from: decoder) }
    }
}

/// Day → highlights lookup, built once per (highlights, indexer) so renderers and the year band never convert
/// dates per frame. Highlights keep their stored order (creation order): the last one wins the tint.
public struct HighlightIndex: Sendable {
    private let byDay: [Int: [Highlight]]
    public let isEmpty: Bool

    public init(_ highlights: [Highlight], indexer: DayIndexer) {
        var map: [Int: [Highlight]] = [:]
        for h in highlights {
            for d in h.sanitized().dayRange(indexer: indexer) { map[d, default: []].append(h) }
        }
        byDay = map
        isEmpty = highlights.isEmpty
    }

    public static let empty = HighlightIndex([], indexer: DayIndexer(calendar: .current))

    public func highlights(on day: Int) -> [Highlight] { byDay[day] ?? [] }
    public func tint(on day: Int) -> HighlightColor? { byDay[day]?.last?.color }
}

/// A highlight's label pill in the all-day area: the days it spans on screen and the row it sits in.
public struct HighlightBar: Equatable, Sendable {
    public let highlight: Highlight
    public let firstDay: Int
    public let lastDay: Int
    public let row: Int
}

extension Highlights {
    /// Rows for the label pills of the highlights that have a label, clipped to `visible`, packed first-fit in
    /// start order (a multi-day highlight spans its days; overlapping ones go in separate rows).
    public static func bars(_ highlights: [Highlight], visible: ClosedRange<Int>, indexer: DayIndexer) -> [HighlightBar] {
        var items: [(h: Highlight, range: ClosedRange<Int>)] = []
        for h in highlights where !h.label.isEmpty {
            let r = h.sanitized().dayRange(indexer: indexer)
            guard r.upperBound >= visible.lowerBound, r.lowerBound <= visible.upperBound else { continue }
            items.append((h, max(r.lowerBound, visible.lowerBound)...min(r.upperBound, visible.upperBound)))
        }
        items.sort { $0.range.lowerBound != $1.range.lowerBound ? $0.range.lowerBound < $1.range.lowerBound
            : $0.range.count > $1.range.count }
        var rowEnds: [Int] = []
        var out: [HighlightBar] = []
        for item in items {
            let row = rowEnds.firstIndex { $0 < item.range.lowerBound } ?? rowEnds.count
            if row == rowEnds.count { rowEnds.append(item.range.upperBound) } else { rowEnds[row] = item.range.upperBound }
            out.append(HighlightBar(highlight: item.h, firstDay: item.range.lowerBound, lastDay: item.range.upperBound, row: row))
        }
        return out
    }
}
