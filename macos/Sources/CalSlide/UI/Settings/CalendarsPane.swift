// UI/Settings/CalendarsPane.swift — Settings → Calendars: the same grouped checkboxes as the sidebar.
import SwiftUI

struct CalendarsPane: View {
    let env: AppEnvironment

    var body: some View {
        Form {
            if env.store.calendars.isEmpty {
                Section {
                    Text(env.store.access == .granted
                         ? "No calendars yet. Add an account in System Settings → Internet Accounts."
                         : "CalSlide can't see your calendars yet. Allow access in the main window.")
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
}
