// App/AppShell+CalSlide.swift — CalSlide's values for the shared app shell (Vendor/app-shell):
// who it is, where its releases are (GitHub "Latest", CalSlide.dmg), where its update settings live, and its
// usage analytics source (Pulse, `calslide`).
import AboutKit
import AppKit
import AppShellCore
import SwiftUI
import TelemetryKit
import UpdaterKit

extension AppIdentity {
    static let calSlide = AppIdentity(
        name: "CalSlide",
        tagline: "Slide through your whole calendar at a glance",
        repo: "vuhpquang/calslide",
        firstYear: 2026,
        // The About and Settings links: CalSlide's own teal, fixed (app-shell views don't follow a later change).
        accent: AccentChoice.teal.color,
        whatsNew: .automatic
    )
}

extension Updater {
    @MainActor static let shared = Updater(
        app: .calSlide, matcher: .dmg,
        settings: UserDefaultsUpdateSettings(defaults: CalSlideDefaults.store)
    )
}

extension WhatsNewTracker {
    @MainActor static let shared = WhatsNewTracker(app: .calSlide, defaults: CalSlideDefaults.store)
}

@MainActor
enum Shell {
    static func showWhatsNew() {
        WhatsNewWindow.show(app: .calSlide, version: AppIdentity.calSlide.version, tracker: WhatsNewTracker.shared)
    }

    /// Anonymous usage analytics to Pulse (source = the App Depot slug). Records `app_launched` (and
    /// `app_updated`); Settings → Updates gets the "Share anonymous usage data" switch. Not for headless runs.
    static func startTelemetry() {
        Telemetry.configure(source: "calslide", identity: .calSlide,
                            settings: UserDefaultsTelemetrySettings(defaults: CalSlideDefaults.store))
    }

    static func showAbout() {
        Usage.opened(.about)
        AboutWindow.show(app: .calSlide, updater: Updater.shared, onWhatsNew: { showWhatsNew() })
    }
}
