// UI/Settings/HighlightsPane.swift — Settings → Highlights: the user's highlighted days as a list (swatch,
// label, dates), with add / remove / edit. Editing opens the same editor the canvas uses, in a popover.
import CalSlideCore
import SwiftUI

struct HighlightsPane: View {
    let env: AppEnvironment
    @State private var selection: UUID?
    @State private var editing: Editing?

    /// What the editor is open on.
    struct Editing: Identifiable {
        let id = UUID()
        let highlight: Highlight
        let isNew: Bool
    }

    var body: some View {
        let prefs = env.prefs
        Form {
            Section {
                if prefs.highlights.isEmpty {
                    Text("No highlighted days. Right-click a day in the calendar to add one.")
                        .foregroundStyle(.secondary)
                } else {
                    List(prefs.highlights, selection: $selection) { h in
                        HighlightRow(highlight: h, indexer: env.indexer)
                            .tag(h.id)
                            .contentShape(Rectangle())
                            .onTapGesture(count: 2) { editing = Editing(highlight: h, isNew: false) }
                    }
                    .frame(minHeight: Theme.Size.highlightList)
                }
            }
            Section {
                HStack(spacing: Theme.Space.s) {
                    Button { add() } label: { Label("Add highlight", systemImage: "plus") }
                    Button { remove() } label: { Label("Remove highlight", systemImage: "minus") }
                        .disabled(selected == nil)
                    Button("Edit…") { if let h = selected { editing = Editing(highlight: h, isNew: false) } }
                        .disabled(selected == nil)
                    Spacer()
                }
                .labelStyle(.iconOnly)
                .popover(item: $editing, arrowEdge: .bottom) { e in
                    HighlightEditorView(highlight: e.highlight, isNew: e.isNew, indexer: env.indexer,
                                        onSave: { saved in
                                            if e.isNew { prefs.addHighlight(saved); selection = saved.id }
                                            else { prefs.updateHighlight(saved) }
                                            editing = nil
                                        },
                                        onCancel: { editing = nil })
                }
            }
        }
        .formStyle(.grouped)
    }

    private var selected: Highlight? {
        env.prefs.highlights.first { $0.id == selection }
    }

    private func add() {
        let date = CalendarDate(day: env.timeline.today, indexer: env.indexer)
        editing = Editing(highlight: Highlight(label: "", color: .blue, start: date, end: date), isNew: true)
    }

    private func remove() {
        guard let id = selection else { return }
        env.prefs.removeHighlight(id: id)
        selection = nil
    }
}

private struct HighlightRow: View {
    let highlight: Highlight
    let indexer: DayIndexer

    var body: some View {
        HStack(spacing: Theme.Space.s) {
            Circle()
                .fill(highlight.color.swiftUIColor)
                .frame(width: Theme.Size.calendarSwatch, height: Theme.Size.calendarSwatch)
                .accessibilityLabel(highlight.color.title)
            Text(highlight.label.isEmpty ? String(localized: "No label") : highlight.label)
                .foregroundStyle(highlight.label.isEmpty ? .secondary : .primary)
            Spacer()
            Text(dates)
                .foregroundStyle(.secondary)
                .monospacedDigit()
        }
    }

    private var dates: String {
        let style = Date.FormatStyle(calendar: indexer.calendar, timeZone: indexer.calendar.timeZone)
            .day().month(.abbreviated).year()
        let first = highlight.start.date(indexer: indexer).formatted(style)
        guard highlight.end != highlight.start else { return first }
        return first + " – " + highlight.end.date(indexer: indexer).formatted(style)
    }
}
