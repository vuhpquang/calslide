// UI/HeaderToggles.swift — the window's toolbar (DESIGN.md §5): ‹ Today › on the leading side, then the
// three toggles (View: Timeline | Tiles, Interaction: Slide | Click, Time slots) and zoom − +. The month
// title is the window's navigation title. Native toolbar items only; the selected toggles take the accent.
// Shown only with the canvas: an access state has nothing to navigate. Nothing here reads the span except
// the zoom buttons (their own views), so a pan doesn't re-evaluate the window's toolbar.
// Each item is its own view so the snapshot mode can lay the same items out offscreen (`ToolbarItemsRow`).
import CalSlideCore
import SwiftUI

struct HeaderToggles: ToolbarContent {
    let env: AppEnvironment

    var body: some ToolbarContent {
        ToolbarItemGroup(placement: .navigation) {
            StepButton(env: env, forward: false)
            TodayButton(env: env)
            StepButton(env: env, forward: true)
        }
        ToolbarItem(placement: .primaryAction) { ViewModePicker(env: env) }
        ToolbarItem(placement: .primaryAction) { InteractionPicker(env: env) }
        ToolbarItem(placement: .primaryAction) { TimeSlotsToggle(env: env) }
        ToolbarItemGroup(placement: .primaryAction) {
            ZoomButton(env: env, zoomIn: false)
            ZoomButton(env: env, zoomIn: true)
        }
    }
}

/// ‹ or ›: the previous / next span (a month in Tiles).
struct StepButton: View {
    let env: AppEnvironment
    let forward: Bool

    var body: some View {
        let tiles = env.prefs.view == .tiles
        Button { env.timeline.key(forward ? .right : .left) } label: {
            if forward {
                Label(tiles ? "Next Month" : "Next", systemImage: "chevron.right")
            } else {
                Label(tiles ? "Previous Month" : "Previous", systemImage: "chevron.left")
            }
        }
        .help(forward ? (tiles ? "Next month (→)" : "Later (→)") : (tiles ? "Previous month (←)" : "Earlier (←)"))
    }
}

struct TodayButton: View {
    let env: AppEnvironment

    var body: some View {
        Button { env.timeline.goToToday() } label: { Text("Today") }
            .help("Go to today (T)")
    }
}

struct ViewModePicker: View {
    let env: AppEnvironment

    var body: some View {
        Picker("View", selection: Binding(get: { env.prefs.view }, set: { env.timeline.setView($0) })) {
            Text("Timeline").tag(ViewMode.timeline)
            Text("Tiles").tag(ViewMode.tiles)
        }
        .pickerStyle(.segmented)
        .help("Timeline or month tiles (⌘1, ⌘2)")
    }
}

struct InteractionPicker: View {
    let env: AppEnvironment

    var body: some View {
        Picker("Interaction", selection: Binding(get: { env.prefs.interaction }, set: { env.timeline.setInteraction($0) })) {
            Text("Slide").tag(Interaction.slide)
            Text("Click").tag(Interaction.click)
        }
        .pickerStyle(.segmented)
        .help("Slide opens the day under the pointer; Click opens the day you click (⌘⇧I)")
    }
}

struct TimeSlotsToggle: View {
    let env: AppEnvironment

    var body: some View {
        Toggle(isOn: Binding(get: { env.prefs.timeSlots }, set: { env.prefs.timeSlots = $0 })) {
            Text("Time slots")
        }
        .toggleStyle(.button)
        .help("Place events at their hour instead of stacking them (⌘⇧T)")
    }
}

/// Zoom − or +: disabled in Tiles and at 7 / 366 days. Its own view, so only it follows the span.
struct ZoomButton: View {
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
