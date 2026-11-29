// UI/Settings/CalendarsPane.swift — Settings → Calendars: the same grouped checkboxes as the sidebar.
import SwiftUI

struct CalendarsPane: View {
    let env: AppEnvironment

    var body: some View {
        Form {
            if env.store.calendars.isEmpty {
                Section {
                    Text(Self.emptyMessage(env.store.access))
                        .foregroundStyle(.secondary)
                }
            } else {
                CalendarList(store: env.store, prefs: env.prefs)
                Section {} footer: {
                    Text("Hidden calendars are left out of the timeline, the tiles and the year band. New calendars show up by themselves.")
                        .font(.callout)
                        .foregroundStyle(.secondary)
                }
            }
        }
        .formStyle(.grouped)
    }

    static func emptyMessage(_ access: CalendarAccess) -> String {
        switch access {
        case .granted: String(localized: "No calendars yet. Add an account in System Settings → Internet Accounts.")
        case .denied: String(localized: "CalSlide can't see your calendars. Turn on calendar access in System Settings → Privacy & Security → Calendars.")
        case .notDetermined: String(localized: "CalSlide can't see your calendars yet. Allow access in the main window.")
        }
    }
}
