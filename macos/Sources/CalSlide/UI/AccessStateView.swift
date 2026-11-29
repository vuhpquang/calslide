// UI/AccessStateView.swift — what the window shows instead of the canvas (and the year band) when there is
// nothing to show yet (DESIGN.md §9): no access asked yet, access denied, or access but no calendars. A calm
// left-aligned column in the middle of the canvas, a small symbol, one button.
import CalSlideCore
import SwiftUI

/// The window's content: the canvas, or one of the access states. Pure, so it is tested.
enum ContentState: Equatable {
    case canvas, requestAccess, denied, noCalendars

    static func make(access: CalendarAccess, calendarCount: Int) -> ContentState {
        switch access {
        case .notDetermined: .requestAccess
        case .denied: .denied
        case .granted: calendarCount == 0 ? .noCalendars : .canvas
        }
    }
}

enum SystemSettingsLink {
    static let calendarsPrivacy = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Calendars")!
    static let internetAccounts = URL(string: "x-apple.systempreferences:com.apple.Internet-Accounts-Settings.extension")!
}

struct AccessStateView: View {
    let state: ContentState
    let store: CalendarStore
    @Environment(\.openURL) private var openURL
    @State private var asking = false

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Space.s) {
            Image(systemName: symbol)
                .font(.title)
                .foregroundStyle(.secondary)
                .accessibilityHidden(true)
                .padding(.bottom, Theme.Space.xxs)
            Text(title)
                .font(.title3.weight(.semibold))
            Text(message)
                .foregroundStyle(Color(nsColor: Theme.secondaryText))  // ≥ 4.5:1 (system secondary is 3.9:1 in light)
                .fixedSize(horizontal: false, vertical: true)
            Button(buttonTitle, action: act)
                .buttonStyle(.borderedProminent)
                .disabled(asking)
                .padding(.top, Theme.Space.s)
        }
        .frame(maxWidth: Theme.Size.statePanel, alignment: .leading)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Color(nsColor: Theme.canvas))
        .accessibilityElement(children: .contain)
    }

    private var symbol: String {
        state == .denied ? "calendar.badge.exclamationmark" : "calendar"
    }

    private var title: String {
        switch state {
        case .requestAccess: String(localized: "See all your calendars in one strip")
        case .denied: String(localized: "CalSlide can't see your calendars")
        case .noCalendars, .canvas: String(localized: "No calendars yet")
        }
    }

    private var message: String {
        switch state {
        case .requestAccess:
            String(localized: "CalSlide shows the events of every calendar on this Mac: iCloud, Google, Exchange and subscriptions. It only reads them and never changes anything.")
        case .denied:
            String(localized: "Calendar access is turned off for CalSlide. Turn it on in System Settings → Privacy & Security → Calendars, then come back here.")
        case .noCalendars, .canvas:
            String(localized: "Add an account in System Settings → Internet Accounts, or subscribe to a calendar in Calendar. It shows up here by itself.")
        }
    }

    private var buttonTitle: String {
        switch state {
        case .requestAccess: String(localized: "Allow access")
        case .denied: String(localized: "Open Privacy Settings")
        case .noCalendars, .canvas: String(localized: "Open Internet Accounts")
        }
    }

    private func act() {
        switch state {
        case .requestAccess:
            asking = true
            Task {
                await store.requestAccess()
                asking = false
            }
        case .denied: openURL(SystemSettingsLink.calendarsPrivacy)
        case .noCalendars, .canvas: openURL(SystemSettingsLink.internetAccounts)
        }
    }
}
