import Foundation

public enum Interaction: String, Codable, Sendable {
    /// The day under the pointer opens, neighbours follow a gaussian falloff.
    case slide
    /// Only the clicked day opens.
    case click
}

public struct Column: Equatable, Sendable {
    public let day: Int
    public let x: Double
    /// Full width of the day; a partially visible first/last day extends past the view edge.
    public let width: Double

    public init(day: Int, x: Double, width: Double) {
        self.day = day
        self.x = x
        self.width = width
    }
}

/// One weighted slot of a 1D layout.
struct Slot: Equatable, Sendable {
    let index: Int
    let x: Double
    let size: Double
}

/// The 1D "open under the focus" weighting, shared by the columns and by the tile grid's rows/columns.
enum SlideWeighting {
    static let sigma = 0.9
    static let maxOpenShare = 0.6
    static let maxOpenOfTotalSpread = 0.9

    /// - Parameters:
    ///   - start/count: visible window in fractional indices (count ≥ 1).
    ///   - total: pixels available along the axis.
    ///   - focus: fractional index under the pointer (slide) or the opened index (click).
    ///   - openSize: wanted size of the focused slot at progress 1 (clamped here).
    static func slots(start: Double, count: Double, total: Double, focus: Double?, progress: Double,
                      openSize: Double, interaction: Interaction) -> [Slot] {
        let end = start + count
        let first = Int(start.rounded(.down))
        let last = max(first, Int(end.rounded(.up)) - 1)
        let days = Array(first...last)

        func vis(_ d: Int) -> Double { min(Double(d + 1), end) - max(Double(d), start) }
        func g(_ d: Int) -> Double {
            guard let focus else { return 0 }
            switch interaction {
            case .slide:
                let dx = Double(d) + 0.5 - focus
                return exp(-(dx * dx) / (2 * sigma * sigma))
            case .click:
                return d == Int(focus.rounded(.down)) ? 1 : 0
            }
        }

        let gSum = days.reduce(0.0) { $0 + g($1) * vis($1) }
        let o = min(openSize, total * maxOpenShare, maxOpenOfTotalSpread * total / max(gSum, 1))
        var amount = 0.0
        if focus != nil, gSum > 0, o > total / count {
            amount = (total - o * count) / (o * gSum - total)
            if !(amount > 0) { amount = 0 }
        }
        let a = amount * min(max(progress, 0), 1)
        let k = total / (count + a * gSum)

        var cursor = 0.0
        return days.map { d in
            let full = k * (1 + a * g(d))
            let visible = full * vis(d)
            let x = d == first ? cursor - (full - visible) : cursor
            cursor += visible
            return Slot(index: d, x: x, size: full)
        }
    }
}

public enum ColumnLayout {
    public static func columns(span: TimeSpan, width: Double, focus: Double?, progress: Double,
                               openWidth: Double, interaction: Interaction) -> [Column] {
        SlideWeighting.slots(start: span.start, count: span.dayCount, total: width, focus: focus,
                             progress: progress, openSize: openWidth, interaction: interaction)
            .map { Column(day: $0.index, x: $0.x, width: $0.size) }
    }
}
