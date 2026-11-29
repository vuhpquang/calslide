// App/CalSlideApp.swift — scenes: the main window and Settings (app-shell's shell).
import AboutKit
import AppKit
import AppShellCore
import SettingsKit
import SwiftUI
import UpdaterKit

@main
struct CalSlideApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var delegate
    @AppStorage("calslide.settings.pane", store: CalSlideDefaults.store) private var settingsPane = "general"

    var body: some Scene {
        Window("CalSlide", id: "main") {
            Text("CalSlide")
                .frame(minWidth: 720, minHeight: 480)
        }
        .defaultSize(width: 1180, height: 720)
        .commands { AppCommands() }

        Settings {
            SettingsShell(app: .calSlide, updater: Updater.shared, panes: [],
                          selection: $settingsPane, onWhatsNew: { Shell.showWhatsNew() })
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

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    func applicationDidFinishLaunching(_ notification: Notification) {
        Updater.shared.startAutomaticChecks()
        WhatsNewTracker.shared.evaluateLaunch()
        if WhatsNewTracker.shared.pendingVersion != nil { Shell.showWhatsNew() }
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { true }
}
