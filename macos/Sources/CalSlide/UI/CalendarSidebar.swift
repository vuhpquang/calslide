// UI/CalendarSidebar.swift — which calendars show (spec goal 9): calendars grouped by account, each a
// stock checkbox with its calendar's colour swatch, one "Show all" / "Hide all" per account. `CalendarList` is the one
// list: the window's sidebar and Settings → Calendars both use it.
import CalSlideCore
import SwiftUI

/// One account (EventKit source) and its calendars, sorted by title.
struct CalendarGroup: Identifiable, Equatable {
    enum Action: Equatable {
        case showAll, hideAll

        var title: String {
            switch self {
            case .showAll: String(localized: "Show all")
            case .hideAll: String(localized: "Hide all")
            }
        }
    }

    let id: String
    let title: String
    let calendars: [CalendarInfo]

    /// Groups by source id (two accounts may share a name), sorted by account title, then by calendar title.
    static func make(_ calendars: [CalendarInfo]) -> [CalendarGroup] {
        Dictionary(grouping: calendars, by: \.sourceID)
            .map { id, list in
                CalendarGroup(id: id, title: list[0].sourceTitle,
                              calendars: list.sorted { $0.title.localizedStandardCompare($1.title) == .orderedAscending })
            }
            .sorted {
                let order = $0.title.localizedStandardCompare($1.title)
                return order == .orderedSame ? $0.id < $1.id : order == .orderedAscending
            }
    }

    /// "Hide all" while every calendar of the account shows, else "Show all".
    func action(hidden: Set<String>) -> Action {
        calendars.contains { hidden.contains($0.id) } ? .showAll : .hideAll
    }
}

/// The grouped checkboxes, as `Section`s: put it in a `List` (sidebar) or a grouped `Form` (Settings).
struct CalendarList: View {
    let store: CalendarStore
    let prefs: Prefs

    var body: some View {
        let hidden = prefs.hiddenCalendars
        ForEach(CalendarGroup.make(store.calendars)) { group in
            Section {
                ForEach(group.calendars) { info in
                    CalendarRow(info: info, shown: Binding(
                        get: { !hidden.contains(info.id) },
                        set: { store.setCalendar(info.id, hidden: !$0) }))
                }
            } header: {
                HStack {
                    Text(verbatim: group.title)
                    Spacer()
                    let action = group.action(hidden: hidden)
                    Button(action.title) {
                        store.setCalendars(group.calendars.map(\.id), hidden: action == .hideAll)
                    }
                    .buttonStyle(.borderless)
                    .controlSize(.small)
                    .foregroundStyle(.secondary)
                    .help(action == .hideAll ? "Hide every calendar of \(group.title)"
                                             : "Show every calendar of \(group.title)")
                }
            }
        }
    }
}

/// A stock checkbox labelled with the calendar's colour swatch and title. The colour is on the swatch, not
/// the checkbox: a tinted checkbox loses its colour in an inactive window, and Settings keeps stock controls.
private struct CalendarRow: View {
    let info: CalendarInfo
    @Binding var shown: Bool

    private var color: Color {
        Color(.sRGB, red: info.color.r, green: info.color.g, blue: info.color.b, opacity: info.color.a)
    }

    var body: some View {
        Toggle(isOn: $shown) {
            HStack(spacing: Theme.Space.s) {
                RoundedRectangle(cornerRadius: Theme.Radius.swatch, style: .continuous)
                    .fill(color)
                    .frame(width: Theme.Size.calendarSwatch, height: Theme.Size.calendarSwatch)
                    .accessibilityHidden(true)
                Text(verbatim: info.title)
                    .lineLimit(1)
                    .truncationMode(.tail)
            }
        }
        .toggleStyle(.checkbox)
        .accessibilityLabel(info.title)
        .accessibilityValue(shown ? Text("Shown") : Text("Hidden"))
    }
}

/// The window's sidebar: the calendar list, or a note while there are none.
struct CalendarSidebar: View {
    let store: CalendarStore
    let prefs: Prefs

    var body: some View {
        List {
            if store.calendars.isEmpty {
                Text("No calendars")
                    .foregroundStyle(.secondary)
            } else {
                CalendarList(store: store, prefs: prefs)
            }
        }
        .listStyle(.sidebar)
        .accessibilityLabel("Calendars")
    }
}
