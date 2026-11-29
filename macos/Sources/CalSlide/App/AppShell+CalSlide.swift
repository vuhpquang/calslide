// App/AppShell+CalSlide.swift — CalSlide's values for the shared app shell (Vendor/app-shell):
// who it is, where its releases are (GitHub "Latest", CalSlide.dmg), where its update settings live.
import AboutKit
import AppKit
import AppShellCore
import SwiftUI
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

    static func showAbout() {
        AboutWindow.show(app: .calSlide, updater: Updater.shared, onWhatsNew: { showWhatsNew() })
    }
}
