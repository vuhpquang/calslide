// App/ViewCommands.swift — the View menu (spec "Menus"): Timeline ⌘1, Tiles ⌘2, Switch to Slide/Click ⌘⇧I,
// Time Slots ⌘⇧T, Hour Range ▸ (Earlier/Later Start ⌥↑/⌥↓, Earlier/Later End ⌥⇧↑/⌥⇧↓, Reset), Zoom In ⌘+
// (⌘= too, hidden: `ZoomInAlternate`), Zoom Out ⌘−, Today ⌘T, Calendar Sidebar ⌘⌥S. Items carry checkmarks for the
// current state and are disabled where they don't apply (zoom in Tiles or at its limits, everything while
// an access state replaces the canvas). The canvas keeps its plain keys (←/→, T, +/−, Esc).
//
// The sidebar item is a checkmarked toggle with a fixed title, not "Show/Hide Sidebar": macOS 26 keeps a
// hidden "Toggle Sidebar" ⌥⌘S item of its own, and a SwiftUI item whose title changes is rebuilt without
// its ⌥⌘S (checked with the snapshot run's menus.txt). The system's ⌃⌘S sidebar group is removed so there
// is one sidebar item.
import AppKit
import CalSlideCore
import Combine
import Observation
import SwiftUI

/// What the View menu and the toolbar show and allow, from the prefs and the span. Pure, so it is tested.
struct ViewMenuState: Equatable {
    var view: ViewMode
    var interaction: Interaction
    var timeSlots: Bool
    var sidebarVisible: Bool
    var dayCount: Double
    /// False while an access state replaces the canvas: nothing to navigate.
    var canvasShown = true
    /// The time-slot hours (View → Hour Range).
    var hours = HourRange.all
    /// The canvas is the key window's first responder and no day summary covers it: Show Day Summary (Space) and
    /// Highlight Day… (⇧⌘H) apply. (Space anywhere else would be taken from that control.)
    var canvasKey = true

    @MainActor
    init(prefs: Prefs, span: TimeSpan, canvasShown: Bool = true, canvasKey: Bool = true) {
        self.init(view: prefs.view, interaction: prefs.interaction, timeSlots: prefs.timeSlots,
                  sidebarVisible: prefs.sidebarVisible, dayCount: span.dayCount, canvasShown: canvasShown,
                  hours: prefs.hourRange, canvasKey: canvasKey)
    }

    init(view: ViewMode, interaction: Interaction, timeSlots: Bool, sidebarVisible: Bool, dayCount: Double,
         canvasShown: Bool = true, hours: HourRange = .all, canvasKey: Bool = true) {
        self.canvasKey = canvasKey
        self.hours = hours
        self.view = view
        self.interaction = interaction
        self.timeSlots = timeSlots
        self.sidebarVisible = sidebarVisible
        self.dayCount = dayCount
        self.canvasShown = canvasShown
    }

    /// Zoom belongs to the Timeline: 7 days to a year.
    var canZoomIn: Bool { canvasShown && view == .timeline && dayCount > TimeSpan.minDays + 1e-6 }
    var canZoomOut: Bool { canvasShown && view == .timeline && dayCount < TimeSpan.maxDays - 1e-6 }

    /// Hour Range items: with time slots on, enabled while the end they move can still move that way.
    func canNudge(_ which: HourHandle, by hours: Int) -> Bool {
        canvasShown && timeSlots && self.hours.canNudge(which, by: hours)
    }
    var canResetHours: Bool { canvasShown && timeSlots && hours != .all }
    var canSummarize: Bool { canvasShown && canvasKey }

    var otherInteraction: Interaction { interaction == .slide ? .click : .slide }
    var interactionToggleTitle: String {
        interaction == .slide ? String(localized: "Switch to Click") : String(localized: "Switch to Slide")
    }
}

/// The View menu's state as an `ObservableObject`: a `Commands` body doesn't track `@Observable` reads,
/// so this mirrors the prefs, span and access into one published value the menu observes.
@MainActor
final class ViewMenuModel: ObservableObject {
    static let shared = ViewMenuModel(env: .shared)

    let env: AppEnvironment
    @Published private(set) var state: ViewMenuState

    init(env: AppEnvironment) {
        self.env = env
        state = Self.read(env)
        observe()
        for name in [NSWindow.didBecomeKeyNotification, NSWindow.didResignKeyNotification] {
            NotificationCenter.default.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated {
                    self?.watchResponder(of: NSApp.keyWindow)
                    self?.refresh()
                }
            }
        }
    }

    /// The first responder isn't announced, so the canvas window's `firstResponder` is observed (KVO) while it
    /// is the key window.
    private var responderObservation: NSKeyValueObservation?

    private func watchResponder(of window: NSWindow?) {
        responderObservation = nil
        guard let window, window === TimelineCanvas.canvasWindow else { return }
        responderObservation = window.observe(\.firstResponder, options: []) { [weak self] _, _ in
            Task { @MainActor [weak self] in self?.refresh() }
        }
    }

    /// Re-reads the state (the key window isn't observable, so window changes call this).
    private func refresh() {
        let fresh = Self.read(env)
        if fresh != state { state = fresh }
    }

    private static func read(_ env: AppEnvironment) -> ViewMenuState {
        let content = ContentState.make(access: env.store.access, calendarCount: env.store.calendars.count)
        // Space belongs to the canvas only while it is the first responder (a sidebar checkbox or a focused
        // toolbar control keeps it).
        let canvasKey = env.timeline.summaryDay == nil
            && NSApp.keyWindow != nil && NSApp.keyWindow === TimelineCanvas.canvasWindow
            && TimelineCanvas.current != nil && NSApp.keyWindow?.firstResponder === TimelineCanvas.current
        return ViewMenuState(prefs: env.prefs, span: env.timeline.span, canvasShown: content == .canvas,
                             canvasKey: canvasKey)
    }

    private func observe() {
        let fresh = withObservationTracking {
            Self.read(env)
        } onChange: { [weak self] in
            Task { @MainActor [weak self] in self?.observe() }
        }
        if fresh != state { state = fresh }
    }
}

struct ViewCommands: Commands {
    @ObservedObject var menu: ViewMenuModel

    var body: some Commands {
        let prefs = menu.env.prefs
        let model = menu.env.timeline
        let state = menu.state

        CommandGroup(before: .toolbar) {
            Toggle("Timeline", isOn: Binding(get: { state.view == .timeline },
                                             set: { if $0 { model.setView(.timeline) } }))
                .keyboardShortcut("1")
                .disabled(!state.canvasShown)
            Toggle("Tiles", isOn: Binding(get: { state.view == .tiles },
                                          set: { if $0 { model.setView(.tiles) } }))
                .keyboardShortcut("2")
                .disabled(!state.canvasShown)
            Divider()
            Button(state.interactionToggleTitle) { model.setInteraction(state.otherInteraction) }
                .keyboardShortcut("i", modifiers: [.command, .shift])
                .disabled(!state.canvasShown)
            Toggle("Time Slots", isOn: Binding(get: { state.timeSlots }, set: { prefs.timeSlots = $0 }))
                .keyboardShortcut("t", modifiers: [.command, .shift])
                .disabled(!state.canvasShown)
            Menu("Hour Range") {
                Button("Earlier Start") { model.nudgeHour(.start, by: -1) }
                    .keyboardShortcut(.upArrow, modifiers: [.option])
                    .disabled(!state.canNudge(.start, by: -1))
                Button("Later Start") { model.nudgeHour(.start, by: 1) }
                    .keyboardShortcut(.downArrow, modifiers: [.option])
                    .disabled(!state.canNudge(.start, by: 1))
                Divider()
                Button("Earlier End") { model.nudgeHour(.end, by: -1) }
                    .keyboardShortcut(.upArrow, modifiers: [.option, .shift])
                    .disabled(!state.canNudge(.end, by: -1))
                Button("Later End") { model.nudgeHour(.end, by: 1) }
                    .keyboardShortcut(.downArrow, modifiers: [.option, .shift])
                    .disabled(!state.canNudge(.end, by: 1))
                Divider()
                Button("Reset to Whole Day") { model.resetHourRange() }
                    .disabled(!state.canResetHours)
            }
            Divider()
            Button("Zoom In") { model.key(.zoomIn) }
                .keyboardShortcut("+")
                .disabled(!state.canZoomIn)
            Button("Zoom Out") { model.key(.zoomOut) }
                .keyboardShortcut("-")
                .disabled(!state.canZoomOut)
            Button("Today") { model.goToToday() }
                .keyboardShortcut("t")
                .disabled(!state.canvasShown)
            Divider()
            Button("Show Day Summary") { model.key(.summary) }
                .keyboardShortcut(.space, modifiers: [])
                .disabled(!state.canSummarize)
            Button("Highlight Day…") { TimelineCanvas.current?.highlightDay(nil) }
                .keyboardShortcut("h", modifiers: [.command, .shift])
                .disabled(!state.canSummarize)
            Divider()
            Toggle("Calendar Sidebar", isOn: Binding(get: { state.sidebarVisible }, set: { prefs.sidebarVisible = $0 }))
                .keyboardShortcut("s", modifiers: [.command, .option])
        }
        CommandGroup(replacing: .sidebar) {}
    }
}

/// ⌘+ needs Shift on a US keyboard, so ⌘= zooms in too, like the system's apps — without a second menu item:
/// a local key monitor on the main window, active while Zoom In is.
@MainActor
enum ZoomInAlternate {
    private static var monitor: Any?

    static func matches(characters: String?, modifiers: NSEvent.ModifierFlags) -> Bool {
        let mods = modifiers.intersection(.deviceIndependentFlagsMask).subtracting([.numericPad, .function, .capsLock])
        return mods == [.command] && characters == "="
    }

    static func install(menu: ViewMenuModel) {
        guard monitor == nil else { return }
        monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak menu] event in
            guard let menu, matches(characters: event.charactersIgnoringModifiers, modifiers: event.modifierFlags),
                  let window = event.window, window === TimelineCanvas.canvasWindow,
                  menu.state.canZoomIn else { return event }
            menu.env.timeline.key(.zoomIn)
            return nil
        }
    }
}
