import Foundation

/// The window's title for what is visible: "December 2026"; "2026" (or "2026–2027") at year zoom;
/// "Nov – Dec 2026" or "Dec 2026 – Jan 2027" when a span shorter than a month crosses months.
public enum SpanTitle {
    /// Spans longer than this many days are named by their year(s).
    public static let yearThreshold = 120.0
    /// Spans shorter than this (shorter than any month) name both months when they cross one.
    public static let rangeThreshold = 28.0

    public static func make(span: TimeSpan, isTiles: Bool, indexer: DayIndexer,
                            locale: Locale = .autoupdatingCurrent) -> String {
        let cal = indexer.calendar
        func style() -> Date.FormatStyle {
            Date.FormatStyle(locale: locale, calendar: cal, timeZone: cal.timeZone)
        }
        let middle = Int((span.start + span.dayCount / 2).rounded(.down))
        if !isTiles && span.dayCount > yearThreshold {
            let first = cal.component(.year, from: indexer.startOfDay(Int(span.start.rounded(.down))))
            let last = cal.component(.year, from: indexer.startOfDay(Int((span.end - 0.001).rounded(.down))))
            return first == last ? String(first) : "\(first)–\(last)"
        }
        if !isTiles && span.dayCount < rangeThreshold {
            // Days at least half visible; a sliver of the next month doesn't count.
            let firstDay = indexer.startOfDay(Int(span.start.rounded()))
            let lastDay = indexer.startOfDay(max(Int(span.start.rounded()), Int(span.end.rounded()) - 1))
            let a = cal.dateComponents([.year, .month], from: firstDay)
            let b = cal.dateComponents([.year, .month], from: lastDay)
            if a != b {
                let to = lastDay.formatted(style().month(.abbreviated).year())
                let from = a.year == b.year
                    ? firstDay.formatted(style().month(.abbreviated))
                    : firstDay.formatted(style().month(.abbreviated).year())
                return "\(from) – \(to)"
            }
        }
        return indexer.startOfDay(middle).formatted(style().month(.wide).year())
    }
}
