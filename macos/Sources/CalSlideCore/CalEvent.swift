import Foundation

public struct RGBA: Hashable, Sendable, Codable {
    public var r: Double
    public var g: Double
    public var b: Double
    public var a: Double

    public init(r: Double, g: Double, b: Double, a: Double = 1) {
        self.r = r
        self.g = g
        self.b = b
        self.a = a
    }
}

public struct CalendarInfo: Identifiable, Hashable, Sendable {
    public let id: String
    public let title: String
    public let color: RGBA
    public let sourceID: String
    public let sourceTitle: String

    public init(id: String, title: String, color: RGBA, sourceID: String, sourceTitle: String) {
        self.id = id
        self.title = title
        self.color = color
        self.sourceID = sourceID
        self.sourceTitle = sourceTitle
    }
}

public struct CalEvent: Identifiable, Hashable, Sendable {
    /// Occurrence id (a recurring event has one id per occurrence).
    public let id: String
    public let calendarID: String
    public let title: String
    public let start: Date
    public let end: Date
    public let isAllDay: Bool
    public let location: String?
    public let notes: String?
    public let url: URL?
    public let attendees: [String]
    /// Shows this occurrence in Apple Calendar (`CalendarAppLink`); nil when there is nothing to link to.
    public let calendarURL: URL?
    /// A completed task (ZenTask): drawn dimmed with a struck-through title. Always false for calendar events.
    public let isDone: Bool

    public init(id: String, calendarID: String, title: String, start: Date, end: Date, isAllDay: Bool,
                location: String?, notes: String?, url: URL?, attendees: [String], calendarURL: URL?,
                isDone: Bool = false) {
        self.isDone = isDone
        self.id = id
        self.calendarID = calendarID
        self.title = title
        self.start = start
        self.end = end
        self.isAllDay = isAllDay
        self.location = location
        self.notes = notes
        self.url = url
        self.attendees = attendees
        self.calendarURL = calendarURL
    }
}
