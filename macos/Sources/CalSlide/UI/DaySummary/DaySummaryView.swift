// UI/DaySummary/DaySummaryView.swift — the day summary sheet, direction C "Day ribbon": a header (‹ ›, the date
// with its highlight pills, close), four stats, a 0–24 h ribbon on the left (work hours lighter, free time empty
// space) and a list on the right: all day, schedule with free gaps, tasks, by calendar. Read-only. Clicking a
// row or a block shows the event's details. Stock SwiftUI; colours from `Theme`.
import AppKit
import CalSlideCore
import SwiftUI

/// The sheet as the main window shows it: follows `TimelineModel.summaryDay`.
struct DaySummarySheet: View {
    let env: AppEnvironment

    var body: some View {
        let model = env.timeline
        if let day = model.summaryDay {
            DaySummaryView(env: env, day: day,
                           onMove: { model.moveSummary(by: $0) },
                           onClose: { model.closeSummary() })
        }
    }
}

struct DaySummaryView: View {
    let env: AppEnvironment
    let day: Int
    var onMove: (Int) -> Void = { _ in }
    var onClose: () -> Void = {}
    /// The sheet's height (snapshots also render it taller, to read what scrolls).
    var height = Theme.Size.daySummary.height

    @State private var hovered: String?
    @State private var selected: String?
    @State private var detailID: String?
    @State private var scrollTarget: String?
    @FocusState private var listFocused: Bool

    var body: some View {
        let content = DaySummaryContent(env: env, day: day)
        VStack(spacing: 0) {
            header(content)
            statRow(content)
            Divider()
            HStack(alignment: .top, spacing: 0) {
                DayRibbon(content: content, hovered: $hovered, onOpen: open)
                    .frame(width: Theme.Size.ribbonWidth)
                    .padding(Theme.Space.l)
                Divider()
                list(content)
            }
        }
        .frame(width: Theme.Size.daySummary.width, height: height)
        .onAppear { listFocused = true }
        .onChange(of: day) { detailID = nil; selected = nil }
    }

    private func open(_ id: String) {
        selected = id
        scrollTarget = id  // the list is lazy: bring the row in, and its popover shows once it exists
        detailID = id
    }

    // MARK: Header and stats

    private func header(_ c: DaySummaryContent) -> some View {
        HStack(spacing: Theme.Space.s) {
            Button { onMove(-1) } label: { Image(systemName: "chevron.left") }
                .keyboardShortcut(.leftArrow, modifiers: [])
                .help("Previous day")
                .accessibilityLabel("Previous day")
            Button { onMove(1) } label: { Image(systemName: "chevron.right") }
                .keyboardShortcut(.rightArrow, modifiers: [])
                .help("Next day")
                .accessibilityLabel("Next day")
            VStack(alignment: .leading, spacing: Theme.Space.xs) {
                Text(c.title)
                    .font(.title3.weight(.semibold))
                if !c.highlights.isEmpty {
                    HStack(spacing: Theme.Space.xs) {
                        ForEach(c.highlights) { h in HighlightPill(highlight: h) }
                    }
                }
            }
            .padding(.leading, Theme.Space.s)
            Spacer()
            Button(action: onClose) { Image(systemName: "xmark") }
                .keyboardShortcut(.cancelAction)
                .help("Close")
                .accessibilityLabel("Close")
        }
        .buttonStyle(.borderless)
        .padding(.horizontal, Theme.Space.l)
        .padding(.vertical, Theme.Space.m)
    }

    private func statRow(_ c: DaySummaryContent) -> some View {
        HStack(alignment: .top, spacing: Theme.Space.l) {
            Stat(value: c.busyText, caption: String(localized: "busy"))
            Stat(value: c.freeText, caption: c.freeCaption)
            Stat(value: c.eventsText, caption: String(localized: "events"))
            Stat(value: c.tasksText, caption: String(localized: "tasks"))
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, Theme.Space.l)
        .padding(.bottom, Theme.Space.m)
    }

    // MARK: List

    private func list(_ c: DaySummaryContent) -> some View {
        ScrollViewReader { proxy in
            listBody(c)
                .onChange(of: scrollTarget) {
                    if let id = scrollTarget {
                        withAnimation(nil) { proxy.scrollTo(id, anchor: .center) }
                        scrollTarget = nil
                    }
                }
        }
    }

    private func listBody(_ c: DaySummaryContent) -> some View {
        List(selection: $selected) {
            if !c.isLoaded {
                Text("Loading…")
                    .foregroundStyle(Color(nsColor: Theme.summaryText))
                    .selectionDisabled()
            } else if let summary = c.summary, summary.isEmpty {
                VStack(alignment: .leading, spacing: Theme.Space.xs) {
                    Text("Nothing on this day")
                    Text(c.freeLine)
                        .foregroundStyle(Color(nsColor: Theme.summaryText))
                }
                .selectionDisabled()
            }
            if let summary = c.summary, c.isLoaded {
                if !summary.allDayEvents.isEmpty {
                    Section("All day") {
                        ForEach(summary.allDayEvents) { row($0, c, time: nil) }
                    }
                }
                if !summary.schedule.isEmpty {
                    Section("Schedule") {
                        ForEach(Array(summary.schedule.enumerated()), id: \.offset) { _, entry in
                            switch entry {
                            case .item(let item): row(item, c, time: c.timeRange(item))
                            case .free(let range): FreeRow(text: c.freeRange(range)).selectionDisabled()
                            }
                        }
                    }
                }
                if !summary.extraTasks.isEmpty {
                    Section("Tasks") {
                        ForEach(summary.extraTasks) { row($0, c, time: $0.event.isAllDay ? nil : c.timeRange($0)) }
                    }
                }
                if !summary.byCalendar.isEmpty {
                    Section("By calendar") {
                        ForEach(summary.byCalendar, id: \.calendar.id) { entry in
                            HStack(spacing: Theme.Space.s) {
                                Swatch(color: c.color(entry.calendar.color))
                                Text(entry.calendar.title)
                                Spacer()
                                Text("\(entry.count)").monospacedDigit().foregroundStyle(Color(nsColor: Theme.summaryText))
                            }
                            .selectionDisabled()
                        }
                    }
                }
            }
        }
        .listStyle(.inset)
        .focused($listFocused)
        .onKeyPress(.return) {
            guard let selected else { return .ignored }
            open(selected)
            return .handled
        }
    }

    private func row(_ item: DaySummary.Item, _ c: DaySummaryContent, time: String?) -> some View {
        Button { open(item.id) } label: {
            HStack(spacing: Theme.Space.s) {
                Swatch(color: c.color(item.calendar?.color))
                VStack(alignment: .leading, spacing: 0) {
                    Text(item.event.title.isEmpty ? String(localized: "New Event") : item.event.title)
                        .strikethrough(item.isDone)
                        .foregroundStyle(item.isDone ? Color(nsColor: Theme.summaryText) : .primary)
                        .lineLimit(1)
                    if let time {
                        Text(time).font(.caption).foregroundStyle(Color(nsColor: Theme.summaryText)).monospacedDigit()
                    } else if item.isSpanning {
                        Text("Day \(item.dayNumber) of \(item.dayCount)").font(.caption).foregroundStyle(Color(nsColor: Theme.summaryText))
                    }
                }
                Spacer(minLength: 0)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .tag(item.id)
        .id(item.id)
        .listRowBackground(hovered == item.id ? Color(nsColor: .selectedContentBackgroundColor).opacity(Theme.hoverRowAlpha) : nil)
        .onHover { inside in hovered = inside ? item.id : (hovered == item.id ? nil : hovered) }
        .popover(isPresented: Binding(get: { detailID == item.id }, set: { if !$0, detailID == item.id { detailID = nil } }),
                 arrowEdge: .leading) {
            if let detail = c.detail(item) {
                EventDetailView(detail: detail, onClose: { detailID = nil },
                                onOpenInCalendar: {
                                    CalendarLink.open(externalID: detail.externalID)
                                    detailID = nil
                                },
                                onOpenInZenTask: {
                                    if let url = detail.taskURL { NSWorkspace.shared.open(url) }
                                    detailID = nil
                                })
            }
        }
    }
}

// MARK: Pieces

private struct Stat: View {
    let value: String
    let caption: String

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(value)
                .font(.title2.weight(.semibold))
                .monospacedDigit()
                .lineLimit(1)
                .minimumScaleFactor(Theme.statMinScale)
            Text(caption)
                .font(.caption)
                .foregroundStyle(Color(nsColor: Theme.summaryText))
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
    }
}

private struct Swatch: View {
    let color: Color

    var body: some View {
        RoundedRectangle(cornerRadius: Theme.Radius.swatch, style: .continuous)
            .fill(color)
            .frame(width: Theme.Size.calendarSwatch, height: Theme.Size.calendarSwatch)
    }
}

private struct FreeRow: View {
    let text: String

    var body: some View {
        HStack(spacing: Theme.Space.s) {
            Image(systemName: "circle.dashed")
                .foregroundStyle(Color(nsColor: Theme.summaryText))
                .frame(width: Theme.Size.calendarSwatch)
            Text(text).foregroundStyle(Color(nsColor: Theme.summaryText)).monospacedDigit()
        }
        .accessibilityElement(children: .combine)
    }
}

private struct HighlightPill: View {
    let highlight: Highlight

    var body: some View {
        HStack(spacing: Theme.Space.xs) {
            Circle().fill(highlight.color.swiftUIColor).frame(width: Theme.Size.calendarSwatch, height: Theme.Size.calendarSwatch)
            Text(highlight.label).font(.caption)
        }
        .padding(.horizontal, Theme.Space.s)
        .padding(.vertical, Theme.Space.xxs)
        .background(highlight.color.swiftUIColor.opacity(Theme.pillWashAlpha), in: Capsule())
    }
}

/// The 0–24 h ribbon: the whole day, labelled every three hours, working hours on the lighter band, items as
/// blocks in their calendar colour (so free time reads as empty space). Hovering a block highlights its row.
private struct DayRibbon: View {
    let content: DaySummaryContent
    @Binding var hovered: String?
    let onOpen: (String) -> Void

    var body: some View {
        GeometryReader { geo in
            let height = geo.size.height
            let laneX = Theme.Size.ribbonLabel, laneW = geo.size.width - Theme.Size.ribbonLabel
            ZStack(alignment: .topLeading) {
                // Off hours: the days-off wash over the lighter canvas band of working hours.
                Rectangle().fill(Color(nsColor: Theme.ribbonOff))
                    .frame(width: laneW, height: height).offset(x: laneX)
                if let work = content.workFractions {
                    Rectangle().fill(Color(nsColor: Theme.card))
                        .frame(width: laneW, height: height * (work.upperBound - work.lowerBound))
                        .offset(x: laneX, y: height * work.lowerBound)
                }
                ForEach(stride(from: 0, through: 21, by: 3).map { $0 }, id: \.self) { h in
                    let y = height * CGFloat(h) / 24
                    if h > 0 {
                        Rectangle().fill(Color(nsColor: .separatorColor))
                            .frame(width: laneW, height: Theme.Size.gridLine).offset(x: laneX, y: y)
                    }
                    Text(content.hourLabel(h))
                        .font(.caption2).foregroundStyle(Color(nsColor: Theme.summaryText)).monospacedDigit()
                        .frame(width: Theme.Size.ribbonLabel - Theme.Space.xs, alignment: .trailing)
                        .offset(y: min(max(y - Theme.ribbonLabelHeight / 2, 0), height - Theme.ribbonLabelHeight))
                }
                ForEach(content.blocks) { b in
                    let w = laneW / CGFloat(b.laneCount)
                    let top = height * CGFloat(b.top), h = max(height * CGFloat(b.bottom - b.top), Theme.Size.ribbonMinBlock)
                    RoundedRectangle(cornerRadius: Theme.Radius.slotTick, style: .continuous)
                        .fill(content.color(b.color, emphasis: b.isDone ? Theme.doneEmphasis : 1))
                        .overlay(RoundedRectangle(cornerRadius: Theme.Radius.slotTick, style: .continuous)
                            .strokeBorder(Color(nsColor: .labelColor), lineWidth: hovered == b.id ? Theme.ribbonHoverOutline : 0))
                        .frame(width: max(w - Theme.Size.gridLine, Theme.ribbonMinBlockWidth), height: h)
                        .offset(x: laneX + w * CGFloat(b.lane), y: top)
                        .onHover { inside in hovered = inside ? b.id : (hovered == b.id ? nil : hovered) }
                        .onTapGesture { onOpen(b.id) }
                        .help(b.accessibilityLabel)
                        .accessibilityLabel(b.accessibilityLabel)
                        .accessibilityAddTraits(.isButton)
                }
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Day ribbon")
    }
}
