import Foundation

/// How much of an event a column of a given width can show.
public enum DetailLevel: Int, Comparable, Sendable {
    case density, tick, title, full

    public static func < (a: DetailLevel, b: DetailLevel) -> Bool { a.rawValue < b.rawValue }

    public static func forColumnWidth(_ w: Double) -> DetailLevel {
        if w >= 120 { return .full }
        if w >= 56 { return .title }
        if w >= 6 { return .tick }
        return .density
    }
}
