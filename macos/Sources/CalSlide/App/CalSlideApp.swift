// App/CalSlideApp.swift — scenes: the main window and Settings (app-shell's shell).
import AboutKit
import AppKit
import AppShellCore
import CalSlideCore
import SettingsKit
import SwiftUI
import UpdaterKit

@main
struct CalSlideApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var delegate
    @AppStorage(Prefs.Key.settingsPane, store: CalSlideDefaults.store) private var settingsPane = "general"

    var body: some Scene {
        Window("CalSlide", id: "main") {
            MainView(env: .shared)
                .frame(minWidth: Theme.Size.windowMinimum.width, minHeight: Theme.Size.windowMinimum.height)
        }
        .defaultSize(width: 1180, height: 720)
        .defaultLaunchBehavior(Snapshot.isRequested || Bench.isRequested ? .suppressed : .automatic)
        .commands {
            AppCommands()
            ViewCommands(menu: .shared)
        }

        Settings {
            SettingsShell(app: .calSlide, updater: Updater.shared, panes: CalSlideSettings.panes(env: .shared),
                          selection: $settingsPane, onWhatsNew: { Shell.showWhatsNew() })
                .onAppear { Usage.opened(.settings) }
        }
    }
}

/// App menu items per the app-shell rule: About, Check for Updates…, What's New while there is one;
/// Settings… ⌘, comes from the Settings scene, Quit ⌘Q from the system.
struct AppCommands: Commands {
    @ObservedObject private var whatsNew = WhatsNewTracker.shared

    var body: some Commands {
        CommandGroup(replacing: .appInfo) {
            Button("About CalSlide") { Shell.showAbout() }
            Button("Check for Updates…") { Updater.shared.check(userInitiated: true) }
            if let title = whatsNew.menuTitle {
                Button(title) { Shell.showWhatsNew() }
            }
        }
        CommandGroup(replacing: .newItem) {}
    }
}

/// CalSlide's own Settings pages, before app-shell's Updates and About.
@MainActor
enum CalSlideSettings {
    static func panes(env: AppEnvironment) -> [SettingsKit.SettingsPane] {
        [
            SettingsKit.SettingsPane(id: "general", title: String(localized: "General"), systemImage: "gearshape") {
                GeneralPane(env: env)
            },
            SettingsKit.SettingsPane(id: "appearance", title: String(localized: "Appearance"), systemImage: "paintpalette") {
                AppearancePane(env: env)
            },
            SettingsKit.SettingsPane(id: "calendars", title: String(localized: "Calendars"), systemImage: "calendar") {
                CalendarsPane(env: env)
            },
            SettingsKit.SettingsPane(id: "highlights", title: String(localized: "Highlights"), systemImage: "highlighter") {
                HighlightsPane(env: env)
            },
        ]
    }
}

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    /// Snapshot and bench runs render offscreen and quit; they never show the window or check for updates.
    private var isHeadless: Bool { Snapshot.isRequested || Bench.isRequested }

    func applicationWillFinishLaunching(_ notification: Notification) {
        if isHeadless { NSApp.setActivationPolicy(.accessory) } else { AppEnvironment.shared.followAppearance() }
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        if isHeadless {
            for window in NSApp.windows { window.orderOut(nil) }
            Task { @MainActor in
                if Bench.isRequested { await Bench.run() } else { await Snapshot.run() }
                exit(0)
            }
            return
        }
        Shell.startTelemetry()
        ZoomInAlternate.install(menu: .shared)
        Updater.shared.startAutomaticChecks()
        WhatsNewTracker.shared.evaluateLaunch()
        if WhatsNewTracker.shared.pendingVersion != nil { Shell.showWhatsNew() }
    }

    func applicationWillTerminate(_ notification: Notification) {
        if !isHeadless { AppEnvironment.shared.spanAutosave?.flush() }
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { !isHeadless }
}
