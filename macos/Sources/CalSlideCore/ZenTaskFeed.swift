import Foundation

/// The local feed ZenTask's Mac app writes for CalSlide (`calendar-feed.json`, format version 1: add fields,
/// never rename). CalSlide only ever reads this file. Times are epoch milliseconds; all-day items run from
/// local midnight to the midnight after their last day. Any file that isn't a valid version 1 feed is "no
/// ZenTask data" (`decode` returns nil), never an error.
public struct ZenTaskFeed: Equatable, Sendable {
    public struct List: Equatable, Sendable {
        public let id: String
        public let name: String
        /// `#RRGGBB`; nil (key missing or null) = a neutral colour.
        public let color: String?
    }

    public struct Item: Equatable, Sendable {
        /// The occurrence id (`t_abc@1764460800000` for a repeat).
        public let id: String
        public let taskId: String
        public let listId: String
        public let title: String
        public let start: Int64
        public let end: Int64
        public let allDay: Bool
        public let done: Bool
    }

    public static let version = 1
    /// The calendar-id prefix of ZenTask lists (`zentask:<listId>`).
    public static let calendarPrefix = "zentask:"
    public static let sourceID = "zentask"
    public static let sourceTitle = "ZenTask"
    /// The colour of a list without one.
    public static let neutral = RGBA(r: 0.56, g: 0.56, b: 0.58)

    public let generatedAt: Int64
    public let lists: [List]
    public let items: [Item]

    /// `~/Library/Application Support/ZenTask/calendar-feed.json` (`ZenTask-dev/` for ZenTask's Debug build).
    public static func defaultURL(dev: Bool, home: URL = FileManager.default.homeDirectoryForCurrentUser) -> URL {
        home.appendingPathComponent("Library/Application Support/\(dev ? "ZenTask-dev" : "ZenTask")/calendar-feed.json")
    }

    /// nil for garbage, a half-written file or a version other than 1.
    public static func decode(_ data: Data) -> ZenTaskFeed? {
        guard let raw = try? JSONDecoder().decode(Raw.self, from: data), raw.version == version else { return nil }
        return ZenTaskFeed(generatedAt: raw.generatedAt ?? 0,
                           lists: raw.lists.map { List(id: $0.id, name: $0.name, color: $0.color) },
                           items: raw.items.map {
                               Item(id: $0.id, taskId: $0.taskId, listId: $0.listId, title: $0.title, start: $0.start,
                                    end: $0.end, allDay: $0.allDay ?? false, done: $0.done ?? false)
                           })
    }

    public static func calendarID(listId: String) -> String { calendarPrefix + listId }

    public func calendars() -> [CalendarInfo] {
        lists.map {
            CalendarInfo(id: Self.calendarID(listId: $0.id), title: $0.name, color: Self.parse($0.color) ?? Self.neutral,
                         sourceID: Self.sourceID, sourceTitle: Self.sourceTitle)
        }
    }

    /// The items overlapping `range` as events (a zero-length item counts when its start is inside).
    public func events(in range: Range<Date>) -> [CalEvent] {
        items.compactMap { i in
            let start = Date(timeIntervalSince1970: Double(i.start) / 1000)
            let end = Date(timeIntervalSince1970: Double(max(i.end, i.start)) / 1000)
            let overlaps = end > start ? (start < range.upperBound && end > range.lowerBound) : range.contains(start)
            guard overlaps else { return nil }
            return CalEvent(id: i.id, calendarID: Self.calendarID(listId: i.listId), title: i.title, start: start,
                            end: end, isAllDay: i.allDay, location: nil, notes: nil,
                            url: Self.taskURL(i.taskId), attendees: [], calendarURL: nil,
                            isDone: i.done)
        }
    }

    /// `zentask://task/<id>` with the id percent-encoded as one path segment (a slash, space, `?` or `#` in an id
    /// would otherwise split or break the URL).
    public static func taskURL(_ taskId: String) -> URL? {
        var allowed = CharacterSet.urlPathAllowed
        allowed.remove(charactersIn: "/")
        guard let encoded = taskId.addingPercentEncoding(withAllowedCharacters: allowed) else { return nil }
        return URL(string: "zentask://task/\(encoded)")
    }

    /// `#RRGGBB` (or without the `#`); nil when it isn't one.
    static func parse(_ hex: String?) -> RGBA? {
        guard var h = hex?.trimmingCharacters(in: .whitespaces) else { return nil }
        if h.hasPrefix("#") { h.removeFirst() }
        guard h.count == 6, let v = UInt32(h, radix: 16) else { return nil }
        return RGBA(r: Double((v >> 16) & 0xFF) / 255, g: Double((v >> 8) & 0xFF) / 255, b: Double(v & 0xFF) / 255)
    }

    private struct Raw: Decodable {
        struct RawList: Decodable {
            let id: String
            let name: String
            let color: String?
        }

        struct RawItem: Decodable {
            let id: String
            let taskId: String
            let listId: String
            let title: String
            let start: Int64
            let end: Int64
            let allDay: Bool?
            let done: Bool?
        }

        let version: Int
        let generatedAt: Int64?
        let lists: [RawList]
        let items: [RawItem]
    }
}
