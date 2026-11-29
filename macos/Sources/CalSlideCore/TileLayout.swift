import CoreGraphics
import Foundation

public struct MonthGrid: Equatable, Sendable {
    public let month: DateComponents
    /// 4–6 rows × 7 day indices, starting on the first weekday it was made with.
    public let weeks: [[Int]]
    /// Day indices that belong to `month`.
    public let monthDays: ClosedRange<Int>

    public init(month: DateComponents, weeks: [[Int]], monthDays: ClosedRange<Int>) {
        self.month = month
        self.weeks = weeks
        self.monthDays = monthDays
    }

    /// Where `day` sits in the grid, nil when the grid doesn't show it.
    public func position(of day: Int) -> (row: Int, col: Int)? {
        guard let row = weeks.firstIndex(where: { $0.contains(day) }), let col = weeks[row].firstIndex(of: day)
        else { return nil }
        return (row, col)
    }

    /// The month containing `day`. `firstWeekday` (1 = Sunday … 7 = Saturday) overrides the calendar's
    /// (Settings → General → First day of week); nil keeps the calendar's.
    public static func make(containing day: Int, indexer: DayIndexer, firstWeekday: Int? = nil) -> MonthGrid {
        let span = TimeSpan.month(containing: day, indexer: indexer)
        let first = Int(span.start)
        let count = Int(span.dayCount)
        let c = indexer.components(first)
        let weekStart = firstWeekday.flatMap { (1...7).contains($0) ? $0 : nil } ?? indexer.firstWeekday
        let offset = ((c.weekday ?? weekStart) - weekStart + 7) % 7
        let rows = (offset + count + 6) / 7
        let origin = first - offset
        let weeks = (0..<rows).map { r in (0..<7).map { origin + r * 7 + $0 } }
        return MonthGrid(month: DateComponents(year: c.year, month: c.month), weeks: weeks,
                         monthDays: first...(first + count - 1))
    }
}

public struct Tile: Equatable, Sendable {
    public let day: Int
    public let row: Int
    public let col: Int
    public let rect: CGRect
    public let inMonth: Bool
}

public enum TileLayout {
    /// `openScale`: the focused row/column targets `openScale ×` its even size (same clamps as columns).
    public static func tiles(grid: MonthGrid, size: CGSize, focus: (row: Int, col: Int)?, progress: Double,
                             openScale: Double, interaction: Interaction) -> [Tile] {
        tiles(grid: grid, in: CGRect(origin: .zero, size: size),
              focus: focus.map { (x: Double($0.col) + 0.5, y: Double($0.row) + 0.5) },
              progress: progress, openScale: openScale, interaction: interaction)
    }

    /// The grid laid out inside `rect`. `focus` is fractional, in tiles (`col + 0.5` / `row + 0.5` = a tile's
    /// centre), so the slide can glide between tiles the way it glides between day columns.
    public static func tiles(grid: MonthGrid, in rect: CGRect, focus: (x: Double, y: Double)?, progress: Double,
                             openScale: Double, interaction: Interaction) -> [Tile] {
        let rows = Double(grid.weeks.count)
        let xs = SlideWeighting.slots(
            start: 0, count: 7, total: rect.width, focus: focus?.x,
            progress: progress, openSize: openScale * rect.width / 7, interaction: interaction)
        let ys = SlideWeighting.slots(
            start: 0, count: rows, total: rect.height, focus: focus?.y,
            progress: progress, openSize: openScale * rect.height / rows, interaction: interaction)
        var out: [Tile] = []
        out.reserveCapacity(grid.weeks.count * 7)
        for (r, week) in grid.weeks.enumerated() {
            for (c, day) in week.enumerated() {
                out.append(Tile(day: day, row: r, col: c,
                                rect: CGRect(x: rect.minX + xs[c].x, y: rect.minY + ys[r].x,
                                             width: xs[c].size, height: ys[r].size),
                                inMonth: grid.monthDays.contains(day)))
            }
        }
        return out
    }
}
