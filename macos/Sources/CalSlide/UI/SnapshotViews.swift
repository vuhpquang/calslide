// UI/SnapshotViews.swift — the window chrome laid out as plain views for the offscreen snapshot mode
// (`Snapshot`): a window's toolbar and the split view's glass sidebar don't draw into a cached bitmap, so the
// same item views and lists are placed on their own. Snapshot-only; the app never shows these.
import AppKit
import AppShellCore
import SettingsKit
import SwiftUI
import UpdaterKit

/// The toolbar's items in their order: ‹ Today › and the month title leading, the toggles and zoom trailing.
struct ToolbarItemsRow: View {
    let env: AppEnvironment

    var body: some View {
        HStack(spacing: Theme.Space.s) {
            StepButton(env: env, forward: false)
            TodayButton(env: env)
            StepButton(env: env, forward: true)
            Text(env.timeline.title)
                .font(.headline)
                .padding(.leading, Theme.Space.s)
            Spacer(minLength: Theme.Space.l)
            ViewModePicker(env: env).fixedSize()
            InteractionPicker(env: env).fixedSize()
            TimeSlotsToggle(env: env)
            ZoomButton(env: env, zoomIn: false)
            ZoomButton(env: env, zoomIn: true)
        }
        .labelStyle(.iconOnly)
        .labelsHidden()
        .padding(.horizontal, Theme.Space.l)
        .tint(env.prefs.accentChoice.color)
    }
}

/// The window's content with the calendar sidebar shown: the sidebar list beside the year band and canvas.
struct SidebarWindowContent: View {
    let env: AppEnvironment

    var body: some View {
        HStack(spacing: 0) {
            CalendarSidebar(store: env.store, prefs: env.prefs)
                .frame(width: ShellTokens.Size.sidebarWidth + Theme.Space.xl)
            Divider()
            TimelineScreen(env: env)
        }
        .tint(env.prefs.accentChoice.color)
    }
}

/// One Settings page as the Settings window shows it.
struct SettingsPreview: View {
    enum Pane: String, CaseIterable {
        case general, appearance, calendars, highlights
        case updates = "updates"
        case about = "about"
    }

    let env: AppEnvironment
    let updater: Updater
    let pane: Pane

    var body: some View {
        SettingsShell(app: .calSlide, updater: updater, panes: CalSlideSettings.panes(env: env),
                      selection: .constant(pane.rawValue), style: Self.style)
    }

    /// The list's own selection is drawn by the system (glass) and comes out as a black capsule in a cached
    /// bitmap, so the snapshot marks the selected page with the system's inactive selection colour instead.
    private static var style: SettingsShellStyle {
        SettingsShellStyle(sidebarRow: { label, selected, _ in
            AnyView(label
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.vertical, Theme.Space.xxs)
                .padding(.horizontal, Theme.Space.xs)
                .background(selected ? Color(nsColor: .unemphasizedSelectedContentBackgroundColor) : .clear,
                            in: RoundedRectangle(cornerRadius: Theme.Radius.event, style: .continuous)))
        })
    }
}

/// The app's icon for the About renders: a bare `.build` binary has no bundle, so the About view would show a
/// generic one. Read from the checkout (`Sources/CalSlide/Resources/AppIcon.png`, what build.sh turns into
/// the .icns); nil when the snapshot runs elsewhere.
enum SnapshotIcon {
    static func fromCheckout(file: String = #filePath) -> NSImage? {
        let url = URL(fileURLWithPath: file).deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("Resources/AppIcon.png")
        return NSImage(contentsOf: url)
    }
}
