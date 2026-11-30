// UI/DaySummary/DaySummaryContent.swift — everything the day summary sheet shows, worked out from the store and
// the prefs for one day (the numbers come from `CalSlideCore.DaySummary`). Plain values, so the view only lays out.
import CalSlideCore
import SwiftUI

@MainActor
struct DaySummaryContent {
    struct Block: Identifiable {
        let id: String
        let title: String
        let color: RGBA?
        /// 0…1 of the day.
        let top: Double
        let bottom: Double
        let lane: Int
        let laneCount: Int
        let isDone: Bool
        /// "Standup, 09:30 – 09:45" (VoiceOver and the tooltip).
        let accessibilityLabel: String
    }

    let env: AppEnvironment
    let day: Int
    /// The day's month has been fetched; until then an empty list means "not yet".
    let isLoaded: Bool
    let summary: DaySummary?
    let title: String
    let highlights: [Highlight]
    let blocks: [Block]
    /// The working hours of the day as fractions of it; nil on a day off.
    let workFractions: ClosedRange<Double>?
    private let calendars: [CalendarInfo]
    private let timeFormatter: DateFormatter

    init(env: AppEnvironment, day: Int) {
        self.env = env
        self.day = day
        let store = env.store, prefs = env.prefs, indexer = env.indexer
        isLoaded = store.isLoaded(day)
        calendars = store.calendars
        timeFormatter = prefs.timeFormat.formatter(calendar: indexer.calendar)
        let style = Date.FormatStyle(calendar: indexer.calendar, timeZone: indexer.calendar.timeZone)
            .weekday(.wide).day().month(.wide).year()
        title = indexer.startOfDay(day).formatted(style)
        highlights = Highlights.covering(day: day, in: prefs.highlights, indexer: indexer)
        let weekday = indexer.calendar.component(.weekday, from: indexer.startOfDay(day))
        let isWorkDay = prefs.workDays.contains(weekday)
        let work = prefs.workingTime
        workFractions = isWorkDay ? (Double(work.start) / 1440)...(Double(work.end) / 1440) : nil
        guard isLoaded else {
            summary = nil
            blocks = []
            return
        }
        let events = store.dayEvents(day)
        let made = DaySummary.make(day: day, events: events.allDay + events.timed,
                                   calendars: Dictionary(calendars.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a }),
                                   workingTime: work, isWorkDay: isWorkDay, indexer: indexer)
        summary = made
        let timedItems = made.timed.compactMap { entry -> DaySummary.Item? in
            if case .item(let i) = entry { return i } else { return nil }
        }
        let frames = EventLayout.timedFrames(DayEvents(day: day, allDay: [], timed: timedItems.map(\.event)),
                                             hours: 0...24, indexer: indexer, minSpan: 0.01)
        let byID = Dictionary(frames.map { ($0.eventID, $0) }, uniquingKeysWith: { a, _ in a })
        // Blocks sit by clock time, like the hour labels and the working band (on a DST day real elapsed time
        // and the clock differ by an hour); lanes come from the layout.
        let range = indexer.dayRange(day), cal = indexer.calendar
        func clockFraction(_ date: Date) -> Double {
            if date <= range.lowerBound { return 0 }
            if date >= range.upperBound { return 1 }
            let c = cal.dateComponents([.hour, .minute, .second], from: date)
            return (Double(c.hour ?? 0) * 3600 + Double(c.minute ?? 0) * 60 + Double(c.second ?? 0)) / 86400
        }
        let formatter = timeFormatter
        blocks = timedItems.compactMap { i in
            guard let f = byID[i.id] else { return nil }
            let title = i.event.title.isEmpty ? String(localized: "New Event") : i.event.title
            let times = i.end > i.start ? "\(formatter.string(from: i.start)) – \(formatter.string(from: i.end))"
                : formatter.string(from: i.start)
            return Block(id: i.id, title: title, color: i.calendar?.color, top: clockFraction(i.start),
                         bottom: max(clockFraction(i.end), clockFraction(i.start)), lane: f.lane, laneCount: f.laneCount,
                         isDone: i.isDone, accessibilityLabel: "\(title), \(times)")
        }
    }

    // MARK: Stats

    var busyText: String { summary.map { DurationText.format(minutes: $0.busyMinutes) } ?? "–" }
    var freeText: String {
        guard let summary else { return "–" }
        return summary.freeWorkMinutes.map { DurationText.format(minutes: $0) } ?? String(localized: "Day off")
    }
    var freeCaption: String {
        summary?.freeWorkMinutes == nil && summary != nil ? String(localized: "no working hours")
            : String(localized: "free in working time")
    }
    var eventsText: String { summary.map { String($0.eventCount) } ?? "–" }
    var tasksText: String { summary.map { String($0.taskCount) } ?? "–" }

    /// The line under "Nothing on this day".
    var freeLine: String {
        guard let minutes = summary?.freeWorkMinutes else { return String(localized: "Day off") }
        return String(localized: "\(DurationText.format(minutes: minutes)) free in working time")
    }

    // MARK: Times and colours

    func timeRange(_ item: DaySummary.Item) -> String {
        let s = timeFormatter.string(from: item.start)
        return item.end > item.start ? "\(s) – \(timeFormatter.string(from: item.end))" : s
    }

    func freeRange(_ range: Range<Date>) -> String {
        String(localized: "Free \(timeFormatter.string(from: range.lowerBound)) – \(timeFormatter.string(from: range.upperBound))")
    }

    func hourLabel(_ hour: Int) -> String { HourLabel.text(hour, format: env.prefs.timeFormat, calendar: env.indexer.calendar) }

    func color(_ c: RGBA?) -> Color {
        guard let c else { return Color(nsColor: .systemGray) }
        return Color(.sRGB, red: c.r, green: c.g, blue: c.b, opacity: c.a)
    }

    /// A block's colour on the ribbon: the calendar colour at tick strength (`emphasis` dims a done task).
    func color(_ c: RGBA?, emphasis: CGFloat) -> Color {
        guard let c else { return Color(nsColor: .systemGray).opacity(emphasis) }
        return Color(.sRGB, red: c.r, green: c.g, blue: c.b, opacity: c.a * Theme.ribbonBlockAlpha * emphasis)
    }

    func detail(_ item: DaySummary.Item) -> EventDetail? {
        EventDetail(event: item.event, calendars: calendars, indexer: env.indexer,
                    timeString: { [timeFormatter] in timeFormatter.string(from: $0) })
    }
}
