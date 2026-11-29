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
    @AppStorage("calslide.settings.pane", store: CalSlideDefaults.store) private var settingsPane = "general"

    var body: some Scene {
        Window("CalSlide", id: "main") {
            MainWindowContent(env: .shared)
                .frame(minWidth: Theme.Size.windowMinimum.width, minHeight: Theme.Size.windowMinimum.height)
        }
        .defaultSize(width: 1180, height: 720)
        .defaultLaunchBehavior(Snapshot.isRequested || Bench.isRequested ? .suppressed : .automatic)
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

/// The main window until Task 9 builds the real chrome: the timeline plus a minimal toolbar.
struct MainWindowContent: View {
    let env: AppEnvironment

    var body: some View {
        TimelineScreen(env: env)
            .navigationTitle(env.timeline.title)
            .toolbar {
                ToolbarItemGroup(placement: .navigation) {
                    Button { env.timeline.key(.left) } label: { Image(systemName: "chevron.left") }
                        .help("Previous")
                    Button("Today") { env.timeline.goToToday() }
                    Button { env.timeline.key(.right) } label: { Image(systemName: "chevron.right") }
                        .help("Next")
                }
                ToolbarItemGroup(placement: .primaryAction) {
                    Picker("View", selection: Binding(
                        get: { env.prefs.view },
                        set: { env.timeline.setView($0) })) {
                        Text("Timeline").tag(ViewMode.timeline)
                        Text("Tiles").tag(ViewMode.tiles)
                    }
                    .pickerStyle(.segmented)
                    Picker("Interaction", selection: Binding(
                        get: { env.prefs.interaction },
                        set: { env.timeline.setInteraction($0) })) {
                        Text("Slide").tag(Interaction.slide)
                        Text("Click").tag(Interaction.click)
                    }
                    .pickerStyle(.segmented)
                    Toggle("Time slots", isOn: Binding(get: { env.prefs.timeSlots }, set: { env.prefs.timeSlots = $0 }))
                        .toggleStyle(.button)
                }
            }
    }
}

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    /// Snapshot and bench runs render offscreen and quit; they never show the window or check for updates.
    private var isHeadless: Bool { Snapshot.isRequested || Bench.isRequested }

    func applicationWillFinishLaunching(_ notification: Notification) {
        if isHeadless { NSApp.setActivationPolicy(.accessory) }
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
        Updater.shared.startAutomaticChecks()
        WhatsNewTracker.shared.evaluateLaunch()
        if WhatsNewTracker.shared.pendingVersion != nil { Shell.showWhatsNew() }
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { !isHeadless }
}
