// UI/HeaderToggles.swift — the window's toolbar (DESIGN.md §5): ‹ Today › on the leading side, then the
// three toggles (View: Timeline | Tiles, Interaction: Slide | Click, Time slots) and zoom − +. The month
// title is the window's navigation title. Native toolbar items only; the selected toggles take the accent.
// Shown only with the canvas: an access state has nothing to navigate. Nothing here reads the span except
// the zoom buttons (their own views), so a pan doesn't re-evaluate the window's toolbar.
import CalSlideCore
import SwiftUI

struct HeaderToggles: ToolbarContent {
    let env: AppEnvironment

    var body: some ToolbarContent {
        let model = env.timeline
        let prefs = env.prefs
        let tiles = prefs.view == .tiles

        ToolbarItemGroup(placement: .navigation) {
            Button { model.key(.left) } label: {
                Label(tiles ? "Previous Month" : "Previous", systemImage: "chevron.left")
            }
            .help(tiles ? "Previous month (←)" : "Earlier (←)")
            Button { model.goToToday() } label: { Text("Today") }
                .help("Go to today (T)")
            Button { model.key(.right) } label: {
                Label(tiles ? "Next Month" : "Next", systemImage: "chevron.right")
            }
            .help(tiles ? "Next month (→)" : "Later (→)")
        }

        ToolbarItem(placement: .primaryAction) {
            Picker("View", selection: Binding(get: { prefs.view }, set: { model.setView($0) })) {
                Text("Timeline").tag(ViewMode.timeline)
                Text("Tiles").tag(ViewMode.tiles)
            }
            .pickerStyle(.segmented)
            .help("Timeline or month tiles (⌘1, ⌘2)")
        }
        ToolbarItem(placement: .primaryAction) {
            Picker("Interaction", selection: Binding(get: { prefs.interaction }, set: { model.setInteraction($0) })) {
                Text("Slide").tag(Interaction.slide)
                Text("Click").tag(Interaction.click)
            }
            .pickerStyle(.segmented)
            .help("Slide opens the day under the pointer; Click opens the day you click (⌘⇧I)")
        }
        ToolbarItem(placement: .primaryAction) {
            Toggle(isOn: Binding(get: { prefs.timeSlots }, set: { prefs.timeSlots = $0 })) {
                Text("Time slots")
            }
            .toggleStyle(.button)
            .help("Place events at their hour instead of stacking them (⌘⇧T)")
        }
        ToolbarItemGroup(placement: .primaryAction) {
            ZoomButton(env: env, zoomIn: false)
            ZoomButton(env: env, zoomIn: true)
        }
    }
}

/// Zoom − or +: disabled in Tiles and at 7 / 366 days. Its own view, so only it follows the span.
private struct ZoomButton: View {
    let env: AppEnvironment
    let zoomIn: Bool

    var body: some View {
        let state = ViewMenuState(prefs: env.prefs, span: env.timeline.span)
        Button { env.timeline.key(zoomIn ? .zoomIn : .zoomOut) } label: {
            Label(zoomIn ? "Zoom In" : "Zoom Out", systemImage: zoomIn ? "plus.magnifyingglass" : "minus.magnifyingglass")
        }
        .help(state.view == .tiles ? "Zoom applies to the Timeline" : (zoomIn ? "Zoom in (+)" : "Zoom out (−)"))
        .disabled(!(zoomIn ? state.canZoomIn : state.canZoomOut))
    }
}
