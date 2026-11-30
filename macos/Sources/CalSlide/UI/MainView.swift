// UI/MainView.swift — the main window: a stock NavigationSplitView whose sidebar (calendars) is hidden by
// default and remembered (⌘⌥S), the native toolbar, and the canvas (year band + timeline or tiles) — or an
// access state in its place. The window's frame is saved under `CalSlideMain`.
import AppKit
import CalSlideCore
import SwiftUI

struct MainView: View {
    let env: AppEnvironment
    /// Frame autosave name; nil for snapshot windows (they must not move the real window's frame).
    var frameAutosaveName: String? = MainView.frameAutosaveName

    static let frameAutosaveName = "CalSlideMain"

    var body: some View {
        let prefs = env.prefs
        let content = ContentState.make(access: env.store.access, calendarCount: env.store.calendars.count)

        NavigationSplitView(columnVisibility: Binding(
            get: { prefs.sidebarVisible ? .all : .detailOnly },
            set: { prefs.sidebarVisible = $0 != .detailOnly })) {
            CalendarSidebar(store: env.store, prefs: prefs)
        } detail: {
            Group {
                if content == .canvas {
                    TimelineScreen(env: env)
                } else {
                    AccessStateView(state: content, store: env.store)
                }
            }
            .navigationTitle(content == .canvas ? env.timeline.title : "CalSlide")
            .toolbar {
                if content == .canvas { HeaderToggles(env: env) }
            }
        }
        .sheet(isPresented: Binding(get: { env.timeline.summaryDay != nil && content == .canvas },
                                    set: { if !$0 { env.timeline.closeSummary() } })) {
            DaySummarySheet(env: env)
                .tint(prefs.accentChoice.color)
        }
        .tint(prefs.accentChoice.color)  // a new Color per choice, so the toolbar re-tints at once
        .background(WindowFrameAutosave(name: frameAutosaveName))
    }
}

/// Gives the hosting window a frame autosave name, restoring the saved frame the first time.
private struct WindowFrameAutosave: NSViewRepresentable {
    let name: String?

    func makeNSView(context: Context) -> AutosaveView {
        let view = AutosaveView()
        view.name = name
        return view
    }

    func updateNSView(_ nsView: AutosaveView, context: Context) {}

    final class AutosaveView: NSView {
        var name: String?

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            guard let window, let name, window.frameAutosaveName != name else { return }
            window.setFrameUsingName(name)
            window.setFrameAutosaveName(name)
        }
    }
}
