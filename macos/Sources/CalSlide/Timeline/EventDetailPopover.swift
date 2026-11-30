// Timeline/EventDetailPopover.swift — read-only event details in an NSPopover: title, when, calendar,
// location, meeting link, notes, attendees, a close button (Esc closes too) and "Open in Calendar".
import AppKit
import CalSlideCore
import SwiftUI

/// What the details popover shows, as plain values.
struct EventDetail {
    let title: String
    let when: String
    let calendarTitle: String
    let calendarColor: Color
    let location: String?
    let meeting: URL?
    let notes: String?
    let attendees: [String]
    let externalID: String?
    /// A ZenTask task: `zentask://task/<id>`, opened by "Open in ZenTask" instead of "Open in Calendar".
    let taskURL: URL?
    let isDone: Bool

    @MainActor
    init(event e: CalEvent, calendars: [CalendarInfo], indexer: DayIndexer, timeString: (Date) -> String) {
        title = e.title.isEmpty ? String(localized: "New Event") : e.title
        let cal = indexer.calendar
        let dayStyle = Date.FormatStyle(calendar: cal, timeZone: cal.timeZone).weekday(.abbreviated).day().month(.abbreviated)
        if e.isAllDay {
            let first = e.start.formatted(dayStyle)
            let lastDay = indexer.index(of: e.end > e.start ? e.end.addingTimeInterval(-1) : e.start)
            let last = lastDay > indexer.index(of: e.start) ? " – " + indexer.startOfDay(lastDay).formatted(dayStyle) : ""
            when = first + last + " · " + String(localized: "all day")
        } else if indexer.index(of: e.start) == indexer.index(of: max(e.start, e.end.addingTimeInterval(-1))) {
            when = "\(e.start.formatted(dayStyle)), \(timeString(e.start)) – \(timeString(e.end))"
        } else {
            when = "\(e.start.formatted(dayStyle)), \(timeString(e.start)) – \(e.end.formatted(dayStyle)), \(timeString(e.end))"
        }
        let info = calendars.first { $0.id == e.calendarID }
        calendarTitle = info.map { "\($0.title) · \($0.sourceTitle)" } ?? ""
        calendarColor = info.map { Color(.sRGB, red: $0.color.r, green: $0.color.g, blue: $0.color.b, opacity: $0.color.a) }
            ?? Color(nsColor: .systemGray)
        location = (e.location?.isEmpty ?? true) ? nil : e.location
        meeting = MeetingLink.find(in: [e.url?.absoluteString, e.location, e.notes].compactMap { $0 }.joined(separator: " "))
        notes = (e.notes?.isEmpty ?? true) ? nil : e.notes
        attendees = e.attendees
        externalID = e.externalID
        taskURL = e.url.flatMap { $0.scheme == "zentask" ? $0 : nil }
        isDone = e.isDone
    }
}

struct EventDetailView: View {
    let detail: EventDetail
    var onClose: () -> Void = {}
    var onOpenInCalendar: () -> Void = {}
    var onOpenInZenTask: () -> Void = {}

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Space.m) {
            HStack(alignment: .firstTextBaseline, spacing: Theme.Space.s) {
                Text(detail.title)
                    .font(.headline)
                    .fixedSize(horizontal: false, vertical: true)
                    .textSelection(.enabled)
                Spacer(minLength: 0)
                Button(action: onClose) {
                    Image(systemName: "xmark")
                }
                .buttonStyle(.borderless)
                .keyboardShortcut(.cancelAction)
                .help("Close")
                .accessibilityLabel("Close")
            }
            Grid(alignment: .leadingFirstTextBaseline, horizontalSpacing: Theme.Space.m, verticalSpacing: Theme.Space.s) {
                row("When") { Text(detail.when) }
                if detail.isDone {
                    row("Status") { Text("Done") }
                }
                row(detail.taskURL == nil ? "Calendar" : "List") {
                    HStack(spacing: Theme.Space.xs + Theme.Space.xxs) {
                        RoundedRectangle(cornerRadius: Theme.Radius.swatch, style: .continuous)
                            .fill(detail.calendarColor)
                            .frame(width: Theme.Size.calendarSwatch, height: Theme.Size.calendarSwatch)
                        Text(detail.calendarTitle)
                    }
                }
                if let location = detail.location {
                    row("Location") { Text(location).textSelection(.enabled) }
                }
                if let meeting = detail.meeting {
                    row("Meeting") {
                        Link(destination: meeting) {
                            Text(meetingLabel(meeting))
                                .lineLimit(1)
                                .truncationMode(.middle)
                        }
                    }
                }
                if !detail.attendees.isEmpty {
                    row("Attendees") { Text(detail.attendees.joined(separator: ", ")) }
                }
                if let notes = detail.notes {
                    row("Notes") {
                        Text(notes)
                            .lineLimit(Theme.Size.detailNotesMaxLines)
                            .textSelection(.enabled)
                    }
                }
            }
            HStack {
                Spacer()
                if detail.taskURL == nil {
                    Button("Open in Calendar", action: onOpenInCalendar)
                } else {
                    Button("Open in ZenTask", action: onOpenInZenTask)
                }
            }
        }
        .font(.callout)
        .padding(Theme.Space.l)
        .frame(width: Theme.Size.detailPopover, alignment: .leading)
    }

    /// "meet.google.com/dzr-hnbc-mqa": the link without its scheme or query.
    private func meetingLabel(_ url: URL) -> String {
        let host = url.host ?? ""
        let path = url.path == "/" ? "" : url.path
        return host.isEmpty ? url.absoluteString : host + path
    }

    private func row<V: View>(_ label: LocalizedStringKey, @ViewBuilder _ value: () -> V) -> some View {
        GridRow {
            Text(label)
                .foregroundStyle(.secondary)
                .gridColumnAlignment(.trailing)
            value()
                .fixedSize(horizontal: false, vertical: true)
        }
    }
}

@MainActor
final class EventDetailPopover: NSObject, NSPopoverDelegate {
    private var popover: NSPopover?
    /// The event shown right now.
    private(set) var eventID: String?
    /// Called with the event id when the popover closes (close button, Esc, click outside).
    var onClose: ((String) -> Void)?
    /// When a mouse-down outside the popover closed it: that click's time and window, so the view under it
    /// can ignore the rest of the click.
    var lastMouseDismissal: (time: TimeInterval, window: NSWindow?)?

    func show(_ detail: EventDetail, id: String, relativeTo rect: CGRect, of view: NSView) {
        close()
        let popover = NSPopover()
        popover.behavior = .transient
        popover.animates = false  // only the slide animates
        popover.delegate = self
        let externalID = detail.externalID
        let taskURL = detail.taskURL
        popover.contentViewController = NSHostingController(rootView: EventDetailView(
            detail: detail,
            onClose: { [weak self] in self?.close() },
            onOpenInCalendar: { [weak self] in
                CalendarLink.open(externalID: externalID)
                self?.close()
            },
            onOpenInZenTask: { [weak self] in
                if let taskURL { NSWorkspace.shared.open(taskURL) }
                self?.close()
            }))
        eventID = id
        self.popover = popover
        popover.show(relativeTo: rect, of: view, preferredEdge: .maxX)
    }

    func close() {
        guard let popover else { return }
        self.popover = nil
        popover.close()
        finish()
    }

    func popoverWillClose(_ notification: Notification) {
        guard let event = NSApp.currentEvent, event.type == .leftMouseDown,
              event.window !== popover?.contentViewController?.view.window else { return }
        lastMouseDismissal = (event.timestamp, event.window)
    }

    func popoverDidClose(_ notification: Notification) {
        if (notification.object as? NSPopover) === popover { popover = nil }
        if popover == nil { finish() }
    }

    private func finish() {
        guard let id = eventID else { return }
        eventID = nil
        onClose?(id)
    }
}

/// Opens an event in Apple Calendar (read-only hand-off; CalSlide never edits).
enum CalendarLink {
    static let calendarBundleID = "com.apple.iCal"

    @MainActor
    static func open(externalID: String?) {
        if let externalID,
           let encoded = externalID.addingPercentEncoding(withAllowedCharacters: .urlHostAllowed),
           let url = URL(string: "ical://ekevent/\(encoded)?method=show&options=more"),
           NSWorkspace.shared.open(url) {
            return
        }
        if let app = NSWorkspace.shared.urlForApplication(withBundleIdentifier: calendarBundleID) {
            NSWorkspace.shared.openApplication(at: app, configuration: NSWorkspace.OpenConfiguration())
        }
    }
}
