// Timeline/HoverCard.swift — Click mode's hover card: after a short delay, a popover beside the hovered
// day lists all its events. It ignores the mouse, so the pointer keeps moving over the canvas underneath.
import AppKit
import CalSlideCore
import SwiftUI

struct HoverCardContent {
    struct Row: Identifiable {
        let id: String
        let color: Color
        let time: String
        let title: String
        var isDone = false
    }

    let title: String
    let rows: [Row]
    let more: Int

    @MainActor
    init(day: Int, events: DayEvents, calendars: [CalendarInfo], indexer: DayIndexer, timeString: (Date) -> String) {
        let colors = Dictionary(calendars.map { ($0.id, $0.color) }, uniquingKeysWith: { a, _ in a })
        func color(_ id: String) -> Color {
            guard let c = colors[id] else { return Color(nsColor: .systemGray) }
            return Color(.sRGB, red: c.r, green: c.g, blue: c.b, opacity: c.a)
        }
        let date = indexer.startOfDay(day)
        title = date.formatted(Date.FormatStyle(calendar: indexer.calendar, timeZone: indexer.calendar.timeZone)
            .weekday(.wide).day().month(.wide))
        let all = events.allDay.map { Row(id: $0.id, color: color($0.calendarID), time: String(localized: "all day"),
                                          title: $0.title, isDone: $0.isDone) }
            + events.timed.map { Row(id: $0.id, color: color($0.calendarID), time: timeString($0.start), title: $0.title,
                                                                           isDone: $0.isDone) }
        rows = Array(all.prefix(Theme.Size.hoverCardMaxEvents))
        more = max(all.count - Theme.Size.hoverCardMaxEvents, 0)
    }
}

struct HoverCardView: View {
    let content: HoverCardContent

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Space.s) {
            Text(content.title)
                .font(.headline)
            if content.rows.isEmpty {
                Text("No events")
                    .foregroundStyle(.secondary)
            } else {
                Grid(alignment: .leadingFirstTextBaseline, horizontalSpacing: Theme.Space.s,
                     verticalSpacing: Theme.Space.xs) {
                    ForEach(content.rows) { row in
                        GridRow {
                            RoundedRectangle(cornerRadius: Theme.Radius.swatch, style: .continuous)
                                .fill(row.color)
                                .frame(width: Theme.Size.calendarSwatch, height: Theme.Size.calendarSwatch)
                            Text(row.time)
                                .monospacedDigit()
                                .foregroundStyle(.secondary)
                            Text(row.title)
                                .strikethrough(row.isDone)
                                .foregroundStyle(row.isDone ? .secondary : .primary)
                                .lineLimit(1)
                                .truncationMode(.tail)
                                .accessibilityValue(row.isDone ? Text("Done") : Text(verbatim: ""))
                        }
                    }
                }
                if content.more > 0 {
                    Text("\(content.more) more")
                        .foregroundStyle(.secondary)
                }
            }
        }
        .font(.callout)
        .padding(Theme.Space.m)
        .frame(width: Theme.Size.hoverCard, alignment: .leading)
    }
}

@MainActor
final class HoverCardController {
    private var popover: NSPopover?
    private var pending: Task<Void, Never>?
    /// The day shown or about to be shown.
    private(set) var day: Int?

    /// Shows the card for `day` after `delay`, unless `hide()` or another `show` comes first.
    func show(day: Int, after delay: Double, relativeTo rect: CGRect, of view: NSView,
              content: @escaping @MainActor () -> HoverCardContent?) {
        hide()
        self.day = day
        pending = Task { @MainActor [weak self, weak view] in
            try? await Task.sleep(for: .seconds(delay))
            guard let self, let view, !Task.isCancelled, self.day == day, view.window != nil,
                  let content = content() else { return }
            let popover = NSPopover()
            popover.behavior = .applicationDefined
            popover.animates = false
            popover.contentViewController = NSHostingController(rootView: HoverCardView(content: content))
            popover.show(relativeTo: rect, of: view, preferredEdge: .maxX)
            popover.contentViewController?.view.window?.ignoresMouseEvents = true
            self.popover = popover
        }
    }

    func hide() {
        pending?.cancel()
        pending = nil
        day = nil
        popover?.close()
        popover = nil
    }
}
