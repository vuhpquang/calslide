// UI/Snapshot.swift — `CALSLIDE_SNAPSHOT=<dir>`: renders the app's states offscreen on fixture calendars
// (now = 2026-12-09 10:30 local), light and dark, as <dir>/<state>-{light,dark}.png, then quits.
// Never touches the real calendars or the installed app. Task 10 adds the remaining states.
// `CALSLIDE_SNAPSHOT_WEEKNUMBERS=1` turns week numbers on for the run (they're off by default).
// Whole windows (toolbar, sidebar, Settings, access states) are real windows parked off screen, captured with
// `screencapture -l`; `menus.txt` lists the View menu's items, shortcuts, checkmarks and enabled state.
import AboutKit
import AppKit
import AppShellCore
import CalSlideCore
import SettingsKit
import SwiftUI
import UpdaterKit

/// A fixture-backed environment at a fixed "now", for snapshots and the bench.
@MainActor
enum FixtureEnvironment {
    static let now: Date = Calendar.current.date(
        from: DateComponents(year: 2026, month: 12, day: 9, hour: 10, minute: 30)) ?? Date()

    static func make(defaults: UserDefaults) -> AppEnvironment {
        let now = Self.now
        return AppEnvironment(source: FixtureSource(now: now), defaults: defaults, reduceMotion: false,
                              clock: { now })
    }
}

@MainActor
enum Snapshot {
    static var isRequested: Bool { ProcessInfo.processInfo.environment["CALSLIDE_SNAPSHOT"] != nil }

    /// The window's content area: 1180 × 720 minus the unified title bar + toolbar.
    static let contentSize = CGSize(width: Theme.Size.windowDefault.width,
                                    height: Theme.Size.windowDefault.height - Theme.Size.toolbar)

    private static let appearances: [(String, NSAppearance.Name)] = [("light", .aqua), ("dark", .darkAqua)]

    enum TimelineState: String, CaseIterable {
        case monthStacked = "timeline-month-stacked"
        case monthSlots = "timeline-month-slots"
        case slideOpen = "timeline-slide-open"
        case clickCard = "timeline-click-card"
        case week = "timeline-week"
        case year = "timeline-year"
        case tiles = "tiles"
        case tilesSlide = "tiles-slide"
        case tilesSlots = "tiles-slots"
        // Task 9b (spec goals 14–16).
        case todayStyles = "today-styles"
        case todayNoBadge = "today-no-badge"
        case accentOrange = "accent-orange"
        case hourHandles = "hour-handles"
        case hourHandlesTiles = "hour-handles-tiles"

        var isTiles: Bool { [.tiles, .tilesSlide, .tilesSlots, .hourHandlesTiles].contains(self) }
        /// The hour-range handles show (as with the pointer in the hour gutter).
        var showsHourHandles: Bool { self == .hourHandles || self == .hourHandlesTiles }
    }

    static func run() async {
        guard let path = ProcessInfo.processInfo.environment["CALSLIDE_SNAPSHOT"] else { return }
        let dir = URL(fileURLWithPath: path)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let env = FixtureEnvironment.make(defaults: CalSlideDefaults.store)
        if ProcessInfo.processInfo.environment["CALSLIDE_SNAPSHOT_WEEKNUMBERS"] == "1" { env.prefs.weekNumbers = true }
        await env.store.waitForLoads()

        for state in TimelineState.allCases {
            prepare(state, env)
            await env.store.waitForLoads()
            for (mode, appearance) in appearances {
                renderTimeline(env, appearance: appearance, handles: state.showsHourHandles,
                               to: dir.appendingPathComponent("\(state.rawValue)-\(mode).png"))
            }
        }
        prepare(.monthStacked, env)

        let indexer = env.indexer
        let today = env.timeline.today
        // Details of Tuesday's design review (it overlaps the customer call): the fullest event in the fixtures.
        let tuesday = today - 1
        if let event = (env.store.dayEvents(tuesday).timed.first { $0.title == "Design review" }
                        ?? env.store.dayEvents(today).timed.first) {
            let detail = EventDetail(event: event, calendars: env.store.calendars, indexer: indexer,
                                     timeString: TimelineData(model: env.timeline, store: env.store, prefs: env.prefs).timeString)
            for (mode, appearance) in appearances {
                renderSwiftUI(EventDetailView(detail: detail), appearance: appearance,
                              to: dir.appendingPathComponent("detail-popover-\(mode).png"))
            }
        }
        // The Click-mode hover card's content (a popover can't render offscreen).
        let data = TimelineData(model: env.timeline, store: env.store, prefs: env.prefs)
        let card = HoverCardContent(day: today, events: env.store.dayEvents(today), calendars: env.store.calendars,
                                    indexer: indexer, timeString: data.timeString)
        for (mode, appearance) in appearances {
            renderSwiftUI(HoverCardView(content: card), appearance: appearance,
                          to: dir.appendingPathComponent("hover-card-\(mode).png"))
        }

        await renderChrome(env, dir: dir)
    }

    // MARK: Window chrome (Task 9)

    /// The main window with its toolbar (and sidebar), the access states, the Settings panes, the View menu.
    private static func renderChrome(_ env: AppEnvironment, dir: URL) async {
        prepare(.monthStacked, env)
        await env.store.waitForLoads()
        let window = Theme.Size.windowDefault
        env.prefs.sidebarVisible = false
        renderWindow(dir, "window", window, MainView(env: env, frameAutosaveName: nil))
        env.prefs.sidebarVisible = true
        renderWindow(dir, "window-sidebar", window, MainView(env: env, frameAutosaveName: nil))
        env.prefs.sidebarVisible = false

        for (name, access, calendars) in [("access-request", CalendarAccess.notDetermined, false),
                                          ("access-denied", .denied, false),
                                          ("no-calendars", .granted, false)] {
            let source = StateSource(access: access, calendars: calendars ? FixtureSource.calendarInfos : [])
            let stateEnv = AppEnvironment(source: source, defaults: CalSlideDefaults.store, reduceMotion: false,
                                          clock: { FixtureEnvironment.now })
            renderWindow(dir, name, window, MainView(env: stateEnv, frameAutosaveName: nil))
        }

        let updater = Updater(app: .calSlide, matcher: .dmg,
                              settings: UserDefaultsUpdateSettings(defaults: CalSlideDefaults.store),
                              transport: UpToDateTransport())
        await updater.checkNow(userInitiated: true)
        let panes = CalSlideSettings.panes(env: env)
        let settingsSize = CGSize(width: ShellTokens.Size.settingsWidth, height: ShellTokens.Size.settingsHeight)
        for pane in ["general", "appearance", "calendars", SettingsShell.updatesPaneID, SettingsShell.aboutPaneID] {
            renderWindow(dir, "settings-\(pane)", settingsSize,
                         SettingsShell(app: .calSlide, updater: updater, panes: panes, selection: .constant(pane)))
        }

        await dumpViewMenu(to: dir.appendingPathComponent("menus.txt"))
    }

    /// A real titled window with its toolbar, parked below every window with one pixel on screen (a window
    /// entirely off screen can't be captured), captured by window id.
    private static func renderWindow<V: View>(_ dir: URL, _ name: String, _ size: CGSize, _ view: V) {
        for (mode, appearance) in appearances {
            let window = ParkedWindow(contentRect: CGRect(origin: .zero, size: size),
                                      styleMask: [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView],
                                      backing: .buffered, defer: false)
            window.level = NSWindow.Level(rawValue: Int(CGWindowLevelForKey(.desktopWindow)))
            window.appearance = NSAppearance(named: appearance)
            window.isReleasedWhenClosed = false
            let controller = NSHostingController(rootView: view.frame(width: size.width, height: size.height))
            controller.sceneBridgingOptions = [.toolbars, .title]
            window.contentViewController = controller
            window.setContentSize(size)
            window.orderFrontRegardless()
            window.setFrameOrigin(ParkedWindow.hiddenOrigin(for: window.frame.size))
            RunLoop.main.run(until: Date().addingTimeInterval(1.2))
            let url = dir.appendingPathComponent("\(name)-\(mode).png")
            let capture = Process()
            capture.executableURL = URL(fileURLWithPath: "/usr/sbin/screencapture")
            capture.arguments = ["-x", "-o", "-l", "\(window.windowNumber)", url.path]
            try? capture.run()
            capture.waitUntilExit()
            print("snapshot: \(url.lastPathComponent) \(Int(window.frame.width))×\(Int(window.frame.height))")
            window.orderOut(nil)
            window.contentViewController = nil
            window.close()
        }
    }

    /// Runs the main run loop for a while (AppKit and SwiftUI layout, menu updates).
    private static func spin(_ seconds: TimeInterval) {
        RunLoop.main.run(until: Date().addingTimeInterval(seconds))
    }

    /// The View menu as the app shows it: default state, then with everything switched (Tiles, Click,
    /// time slots, sidebar) to check that checkmarks, titles and enabled states follow.
    private static func dumpViewMenu(to url: URL) async {
        let shared = AppEnvironment.shared
        func describe(_ heading: String) async -> String {
            // Main-actor tasks (the menu model re-reading the prefs) only run when this task yields.
            try? await Task.sleep(for: .milliseconds(300))
            spin(0.3)
            guard let view = NSApp.mainMenu?.items.first(where: { $0.submenu?.title == "View" })?.submenu else {
                return "\(heading)\n  (no View menu)\n"
            }
            view.delegate?.menuNeedsUpdate?(view)
            view.update()
            var lines = [heading]
            func list(_ menu: NSMenu, indent: String) {
                menu.update()
                for item in menu.items {
                    if item.isSeparatorItem { lines.append("\(indent)----"); continue }
                    var mods = ""
                    if item.keyEquivalentModifierMask.contains(.control) { mods += "⌃" }
                    if item.keyEquivalentModifierMask.contains(.option) { mods += "⌥" }
                    if item.keyEquivalentModifierMask.contains(.shift) { mods += "⇧" }
                    if item.keyEquivalentModifierMask.contains(.command) { mods += "⌘" }
                    let key = item.keyEquivalent.isEmpty ? "" : " \(mods)\(Self.keyName(item.keyEquivalent))"
                    let check = item.state == .on ? "✓ " : "  "
                    lines.append("\(indent)\(check)\(item.title)\(key)\(item.isEnabled ? "" : "  [disabled]")")
                    if let sub = item.submenu { list(sub, indent: indent + "    ") }
                }
            }
            list(view, indent: "  ")
            return lines.joined(separator: "\n") + "\n"
        }
        var out = await describe("Default (Timeline, Slide, time slots off, sidebar hidden):")
        shared.timeline.setView(.tiles)
        shared.timeline.setInteraction(.click)
        shared.prefs.timeSlots = true
        shared.prefs.sidebarVisible = true
        out += await describe("Tiles, Click, time slots on, sidebar shown:")
        shared.timeline.setView(.timeline)
        shared.timeline.span = TimeSpan(start: shared.timeline.span.start, dayCount: TimeSpan.minDays)
        out += await describe("Timeline at 7 days (zoom in disabled):")
        try? out.write(to: url, atomically: true, encoding: .utf8)
        print("snapshot: \(url.lastPathComponent)")
    }

    /// A key equivalent as the menu shows it (arrows as ↑ ↓).
    private static func keyName(_ key: String) -> String {
        switch key.unicodeScalars.first.map({ Int($0.value) }) {
        case NSUpArrowFunctionKey: "↑"
        case NSDownArrowFunctionKey: "↓"
        default: key.uppercased()
        }
    }

    private static func prepare(_ state: TimelineState, _ env: AppEnvironment) {
        let model = env.timeline
        let today = model.today
        model.setView(state.isTiles ? .tiles : .timeline)
        model.setInteraction(.slide)
        env.prefs.timeSlots = false
        env.prefs.accentChoice = .teal
        env.prefs.todayBorder = true
        env.prefs.todayBackground = true
        env.prefs.todayBadge = true
        env.prefs.hourRange = .all
        model.span = TimeSpan.month(containing: today, indexer: env.indexer)
        model.pose(focus: nil, progress: 0)
        switch state {
        case .monthStacked:
            break
        case .monthSlots:
            env.prefs.timeSlots = true
        case .slideOpen:
            model.pose(focus: Double(today) + 0.5, progress: 1)
        case .clickCard:
            model.setInteraction(.click)
            model.width = Double(contentSize.width)
            model.hitRegions = []
            if let column = model.columns(width: model.width).first(where: { $0.day == today }) {
                _ = model.click(x: column.x + column.width / 2, y: 300)
            }
        case .week:
            let weekday = env.indexer.calendar.component(.weekday, from: env.indexer.startOfDay(today))
            let offset = (weekday - model.firstWeekday + 7) % 7
            model.span = TimeSpan(start: Double(today - offset), dayCount: 7)
        case .year:
            let year = env.indexer.calendar.component(.year, from: env.indexer.startOfDay(today))
            let jan1 = env.indexer.calendar.date(from: DateComponents(year: year, month: 1, day: 1)) ?? Date()
            let first = env.indexer.index(of: jan1)
            let next = env.indexer.calendar.date(from: DateComponents(year: year + 1, month: 1, day: 1)) ?? Date()
            model.span = TimeSpan(start: Double(first), dayCount: Double(env.indexer.index(of: next) - first))
        case .tiles:
            break
        case .tilesSlide, .tilesSlots, .hourHandlesTiles:
            env.prefs.timeSlots = state != .tilesSlide
            if state == .hourHandlesTiles { env.prefs.hourRange = HourRange(start: 8, end: 20) }
            if let at = model.monthGrid.position(of: today) {
                model.pose(focus: Double(at.col) + 0.5, row: Double(at.row) + 0.5, progress: 1)
            }
        case .todayStyles, .todayNoBadge:
            // Two weeks around today: wide enough columns to see the border, the wash and the badge.
            model.span = TimeSpan(start: Double(today - 6), dayCount: 14)
            env.prefs.todayBadge = state == .todayStyles
        case .accentOrange:
            env.prefs.accentChoice = .orange
            model.pose(focus: Double(today) + 0.5, progress: 1)
        case .hourHandles:
            env.prefs.timeSlots = true
            env.prefs.hourRange = HourRange(start: 8, end: 20)
        }
    }

    /// The overview band over the canvas (timeline or tiles, by the view pref), like the window's content.
    private static func renderTimeline(_ env: AppEnvironment, appearance: NSAppearance.Name, handles: Bool = false,
                                       to url: URL) {
        let size = contentSize
        let container = FlippedView(frame: CGRect(origin: .zero, size: size))
        let band = OverviewBand(model: env.timeline, store: env.store)
        band.frame = CGRect(x: 0, y: 0, width: size.width, height: Theme.Size.overview)
        let canvas = env.prefs.view == .tiles
            ? TilesCanvas(model: env.timeline, store: env.store, prefs: env.prefs)
            : TimelineCanvas(model: env.timeline, store: env.store, prefs: env.prefs)
        canvas.frame = CGRect(x: 0, y: Theme.Size.overview, width: size.width, height: size.height - Theme.Size.overview)
        canvas.pointerInHourGutter = handles
        container.addSubview(band)
        container.addSubview(canvas)
        capture(container, appearance: appearance, to: url)
    }

    private static func renderSwiftUI<V: View>(_ view: V, appearance: NSAppearance.Name, to url: URL) {
        let hosting = NSHostingView(rootView: view.background(Color(nsColor: .windowBackgroundColor)))
        hosting.appearance = NSAppearance(named: appearance)
        hosting.frame = CGRect(origin: .zero, size: hosting.fittingSize)
        capture(hosting, appearance: appearance, to: url)
    }

    private static func capture(_ view: NSView, appearance: NSAppearance.Name, to url: URL) {
        let window = NSWindow(contentRect: view.frame, styleMask: [.borderless], backing: .buffered, defer: false)
        window.appearance = NSAppearance(named: appearance)
        window.contentView = view
        RunLoop.current.run(until: Date().addingTimeInterval(0.3))
        view.layoutSubtreeIfNeeded()
        guard let rep = view.bitmapImageRepForCachingDisplay(in: view.bounds) else { return }
        view.cacheDisplay(in: view.bounds, to: rep)
        try? rep.representation(using: .png, properties: [:])?.write(to: url)
        print("snapshot: \(url.lastPathComponent) \(Int(view.bounds.width))×\(Int(view.bounds.height))")
        window.contentView = nil
    }
}

/// A window that may sit where AppKit wouldn't put one (one pixel on screen, below everything).
final class ParkedWindow: NSWindow {
    override func constrainFrameRect(_ frameRect: NSRect, to screen: NSScreen?) -> NSRect { frameRect }

    static func hiddenOrigin(for size: NSSize) -> NSPoint {
        let screen = NSScreen.screens.first?.frame ?? .zero
        return NSPoint(x: screen.minX - size.width + 1, y: screen.minY - size.height + 1)
    }
}

/// An event source stuck in one access state, for the access-state renders.
@MainActor
final class StateSource: EventSource {
    let access: CalendarAccess
    private let list: [CalendarInfo]
    var onChange: (@MainActor () -> Void)?

    init(access: CalendarAccess, calendars: [CalendarInfo]) {
        self.access = access
        list = calendars
    }

    func requestAccess() async -> CalendarAccess { access }
    func calendars() -> [CalendarInfo] { access == .granted ? list : [] }
    func events(in range: Range<Date>) async -> [CalEvent] { [] }
}

/// Offline updater for the Settings renders: the latest release is the running version.
struct UpToDateTransport: UpdateTransport {
    func latestRelease(repo: String, userAgent: String) async throws -> Release {
        Release(tagName: "v\(AppIdentity.calSlide.version)", body: nil, publishedAt: nil,
                assets: [.init(name: "CalSlide.dmg", url: URL(string: "https://example.invalid/CalSlide.dmg")!)])
    }

    func release(repo: String, tag: String, userAgent: String) async throws -> Release {
        try await latestRelease(repo: repo, userAgent: userAgent)
    }

    func download(_ url: URL) async throws -> URL { throw URLError(.cancelled) }
}

final class FlippedView: NSView {
    override var isFlipped: Bool { true }
}
