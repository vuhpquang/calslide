// Timeline/HighlightEditor.swift — the highlight editor: label, colour swatches, From / To, Save and Cancel.
// One view for both places it opens: a popover over the canvas (right-click → Highlight…, or after dragging
// across day headers) and a popover in Settings → Highlights. Stock controls only.
import AppKit
import CalSlideCore
import SwiftUI

extension HighlightColor {
    /// The name VoiceOver and tooltips use.
    var title: String {
        switch self {
        case .red: String(localized: "Red")
        case .orange: String(localized: "Orange")
        case .yellow: String(localized: "Yellow")
        case .green: String(localized: "Green")
        case .teal: String(localized: "Teal")
        case .blue: String(localized: "Blue")
        case .purple: String(localized: "Purple")
        case .pink: String(localized: "Pink")
        case .gray: String(localized: "Gray")
        }
    }

    /// The colour as a SwiftUI colour (follows the appearance).
    var swiftUIColor: Color {
        Color(nsColor: NSColor(name: nil) { appearance in Theme.highlightColor(self, dark: Theme.isDark(appearance)) })
    }
}

struct HighlightEditorView: View {
    @State private var draft: Highlight
    let isNew: Bool
    let indexer: DayIndexer
    let onSave: (Highlight) -> Void
    let onCancel: () -> Void
    @FocusState private var labelFocused: Bool

    init(highlight: Highlight, isNew: Bool, indexer: DayIndexer,
         onSave: @escaping (Highlight) -> Void, onCancel: @escaping () -> Void) {
        _draft = State(initialValue: highlight)
        self.isNew = isNew
        self.indexer = indexer
        self.onSave = onSave
        self.onCancel = onCancel
    }

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Space.m) {
            Text(isNew ? "New highlight" : "Edit highlight")
                .font(.headline)
            TextField("Label", text: $draft.label)
                .focused($labelFocused)
                .onSubmit(save)
            HStack(spacing: Theme.Space.s) {
                ForEach(HighlightColor.allCases, id: \.self) { color in
                    Swatch(color: color, selected: draft.color == color) { draft.color = color }
                }
            }
            HStack(alignment: .top, spacing: Theme.Space.m) {
                dateField("From", date: $draft.start)
                dateField("To", date: $draft.end)
            }
            if let note = rangeNote {
                Text(note)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            HStack {
                Button("Cancel", role: .cancel, action: onCancel)
                    .keyboardShortcut(.cancelAction)
                Spacer()
                Button("Save", action: save)
                    .keyboardShortcut(.defaultAction)
                    .buttonStyle(.borderedProminent)
            }
        }
        .padding(Theme.Space.l)
        .frame(width: Theme.Size.highlightEditor)
        .tint(Color(nsColor: Theme.accent))  // the popover is its own window: it doesn't inherit the main window's tint
        .onAppear { labelFocused = true }
    }

    private func dateField(_ title: LocalizedStringKey, date: Binding<CalendarDate>) -> some View {
        VStack(alignment: .leading, spacing: Theme.Space.xs) {
            Text(title).font(.caption).foregroundStyle(.secondary)
            DatePicker(title, selection: Binding(get: { date.wrappedValue.date(indexer: indexer) },
                                                 set: { date.wrappedValue = CalendarDate(date: $0, indexer: indexer) }),
                       displayedComponents: .date)
                .labelsHidden()
                .datePickerStyle(.field)
                .environment(\.calendar, indexer.calendar)
                .environment(\.timeZone, indexer.calendar.timeZone)
        }
    }

    /// What Save will change in the dates, said before it does.
    private var rangeNote: String? {
        let style = Date.FormatStyle(calendar: indexer.calendar, timeZone: indexer.calendar.timeZone)
            .day().month(.abbreviated).year()
        if draft.end < draft.start { return String(localized: "To is before From: Save swaps the two dates.") }
        if draft.dayCount > Highlight.maxDays {
            let last = draft.start.adding(days: Highlight.maxDays - 1).date(indexer: indexer).formatted(style)
            return String(localized: "A highlight lasts at most \(Highlight.maxDays) days: Save ends it on \(last).")
        }
        return nil
    }

    private func save() { onSave(draft.sanitized()) }

    private struct Swatch: View {
        let color: HighlightColor
        let selected: Bool
        let action: () -> Void

        var body: some View {
            Button(action: action) {
                Circle()
                    .fill(color.swiftUIColor)
                    .frame(width: Theme.Size.accentSwatch, height: Theme.Size.accentSwatch)
                    .overlay {
                        if selected {
                            Image(systemName: "checkmark")
                                .font(.caption.weight(.bold))
                                .foregroundStyle(Color(nsColor: .textBackgroundColor))
                        }
                    }
            }
            .buttonStyle(.plain)
            .help(color.title)
            .accessibilityLabel(color.title)
            .accessibilityAddTraits(selected ? .isSelected : [])
        }
    }
}

/// Shows the editor in a popover over the canvas; `onClose` runs however the popover goes away.
@MainActor
final class HighlightEditorController: NSObject, NSPopoverDelegate {
    private var popover: NSPopover?
    private var onClose: (() -> Void)?

    var isShown: Bool { popover != nil }

    func show(_ highlight: Highlight, isNew: Bool, indexer: DayIndexer, relativeTo rect: CGRect, of view: NSView,
              onSave: @escaping (Highlight) -> Void, onClose: @escaping () -> Void) {
        close()
        let popover = NSPopover()
        popover.behavior = .transient
        popover.animates = false  // only the slide animates
        popover.delegate = self
        popover.contentViewController = NSHostingController(rootView: HighlightEditorView(
            highlight: highlight, isNew: isNew, indexer: indexer,
            onSave: { [weak self] saved in
                onSave(saved)
                self?.close()
            },
            onCancel: { [weak self] in self?.close() }))
        self.popover = popover
        self.onClose = onClose
        popover.show(relativeTo: rect, of: view, preferredEdge: .maxY)
    }

    func close() {
        guard let popover else { return }
        self.popover = nil
        popover.close()
        finish()
    }

    func popoverDidClose(_ notification: Notification) {
        if (notification.object as? NSPopover) === popover { popover = nil }
        if popover == nil { finish() }
    }

    private func finish() {
        let callback = onClose
        onClose = nil
        callback?()
    }
}
