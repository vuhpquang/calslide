// UI/Snapshot.swift — `CALSLIDE_SNAPSHOT=<dir>`: renders the app's states offscreen on fixture calendars
// (now = 2026-12-09 10:30 local), light and dark, as <dir>/<state>-{light,dark}.png, then quits.
// Never touches the real calendars or the installed app.
// `CALSLIDE_SNAPSHOT_WEEKNUMBERS=1` turns week numbers on for the run (they're off by default).
// Everything is drawn offscreen with `cacheDisplay`, so it works with the screen locked and needs no Screen
// Recording grant. `menus.txt` lists the View menu's items, shortcuts, checkmarks and enabled state.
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
        // 0.4.1: the gutter with AM/PM hours.
        case hourHandles12h = "hour-handles-12h"
        // 0.2.0: appearance choice and working time.
        case appearanceDarkForced = "appearance-dark-forced"
        case workingTimeSlots = "working-time-slots"
        case workingTimeTiles = "working-time-tiles"
        // 0.3.0: custom highlighted days.
        case highlightsTimeline = "highlights-timeline"
        case highlightsSlots = "highlights-slots"
        case highlightsTiles = "highlights-tiles"
        case highlightsOpen = "highlights-open"
        case highlightSelecting = "highlight-selecting"
        case highlightSelectingTiles = "highlight-selecting-tiles"

        var isTiles: Bool {
            [.tiles, .tilesSlide, .tilesSlots, .hourHandlesTiles, .workingTimeTiles, .highlightsTiles,
             .highlightSelectingTiles].contains(self)
        }
        /// The hour-range handles show (as with the pointer in the hour gutter).
        var showsHourHandles: Bool { [.hourHandles, .hourHandlesTiles, .hourHandles12h].contains(self) }
    }

    static func run() async {
        guard let path = ProcessInfo.processInfo.environment["CALSLIDE_SNAPSHOT"] else { return }
        let dir = URL(fileURLWithPath: path)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        if Bundle.main.bundleIdentifier == nil, let icon = SnapshotIcon.fromCheckout() { NSApp.applicationIconImage = icon }
        let env = FixtureEnvironment.make(defaults: CalSlideDefaults.store)
        if ProcessInfo.processInfo.environment["CALSLIDE_SNAPSHOT_WEEKNUMBERS"] == "1" { env.prefs.weekNumbers = true }
        await env.store.waitForLoads()

        for state in TimelineState.allCases {
            if state == .appearanceDarkForced {
                await renderForcedDark(env, dir: dir)
                continue
            }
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

        await renderZenTask(dir: dir)
        await renderChrome(env, dir: dir)
    }

    // MARK: Window chrome

    /// The toolbar's items, the sidebar, the access states, the Settings panes, the About window, the View
    /// menu. All offscreen (they render with the screen locked): a window's toolbar and the split view's
    /// glass sidebar don't draw into a cached bitmap, so the same views are laid out on their own.
    private static func renderChrome(_ env: AppEnvironment, dir: URL) async {
        prepare(.monthStacked, env)
        await env.store.waitForLoads()
        let width = Theme.Size.windowDefault.width
        renderHosted(dir, "window-toolbar", size: CGSize(width: width, height: Theme.Size.toolbar),
                     ToolbarItemsRow(env: env))
        renderHosted(dir, "window-sidebar", size: contentSize, SidebarWindowContent(env: env))

        for (name, access) in [("access-request", CalendarAccess.notDetermined), ("access-denied", .denied),
                               ("no-calendars", .granted)] {
            let source = StateSource(access: access, calendars: [])
            let stateEnv = AppEnvironment(source: source, defaults: CalSlideDefaults.store, reduceMotion: false,
                                          clock: { FixtureEnvironment.now })
            let state = ContentState.make(access: stateEnv.store.access, calendarCount: stateEnv.store.calendars.count)
            renderHosted(dir, name, size: contentSize, AccessStateView(state: state, store: stateEnv.store)
                .tint(env.prefs.accentChoice.color))  // as MainView tints the window
        }

        let updater = Updater(app: .calSlide, matcher: .dmg,
                              settings: UserDefaultsUpdateSettings(defaults: CalSlideDefaults.store),
                              transport: UpToDateTransport())
        await updater.checkNow(userInitiated: true)
        let settingsSize = CGSize(width: ShellTokens.Size.settingsWidth, height: ShellTokens.Size.settingsHeight)
        // The highlight editor (a popover can't render offscreen), new and editing.
        let sample = fixtureHighlights(today: env.timeline.today, env)[1]
        for (name, highlight, isNew) in [("highlight-editor", sample, false),
                                         ("highlight-editor-new", Highlight(label: "", color: .blue,
                                                                            start: sample.start, end: sample.start), true),
                                         ("highlight-editor-note", Highlight(label: "Backwards", color: .orange,
                                                                             start: sample.end, end: sample.start), false)] {
            let editor = HighlightEditorView(highlight: highlight, isNew: isNew, indexer: env.indexer,
                                             onSave: { _ in }, onCancel: {})
            renderHosted(dir, name, size: nil, editor)
        }
        // Settings → Highlights: filled (the loop below), then empty.
        setHighlights(fixtureHighlights(today: env.timeline.today, env), env)
        for pane in SettingsPreview.Pane.allCases {
            renderHosted(dir, "settings-\(pane.rawValue)", size: settingsSize,
                         SettingsPreview(env: env, updater: updater, pane: pane))
        }
        setHighlights([], env)
        renderHosted(dir, "settings-highlights-empty", size: settingsSize,
                     SettingsPreview(env: env, updater: updater, pane: .highlights))
        // The whole Appearance pane (the stock window scrolls it), to read the Working time rows.
        renderHosted(dir, "settings-appearance-full", size: CGSize(width: settingsSize.width, height: 900),
                     SettingsPreview(env: env, updater: updater, pane: .appearance))
        // Settings → Appearance with the choice on Dark.
        for mode in [AppearanceMode.dark, .light] {
            applyForced(mode, env)
            renderHosted(dir, "settings-appearance-\(mode.rawValue)-forced", size: settingsSize, forced: true,
                         SettingsPreview(env: env, updater: updater, pane: .appearance))
        }
        applyForced(.system, env)
        // The About window at its own fitting size (it once collapsed to 170 pt in another app).
        renderHosted(dir, "about", size: nil, expectWidth: ShellTokens.Size.aboutWidth,
                     AboutView(app: .calSlide, updater: updater))

        await dumpViewMenu(to: dir.appendingPathComponent("menus.txt"))
    }

    /// A SwiftUI view in a hosting view at `size` (nil: its fitting size), drawn offscreen per appearance.
    private static func renderHosted<V: View>(_ dir: URL, _ name: String, size: CGSize?, expectWidth: CGFloat? = nil,
                                              forced: Bool = false, _ view: V) {
        if forced {
            // No appearance of its own: the window inherits `NSApp.appearance`, as in the app.
            let root = size.map { AnyView(view.frame(width: $0.width, height: $0.height)) } ?? AnyView(view)
            let host = NSHostingView(rootView: root
                .background(Color(nsColor: .windowBackgroundColor))
                .environment(\.controlActiveState, .key))
            host.frame = CGRect(origin: .zero, size: size ?? host.fittingSize)
            capture(host, appearance: nil, settle: 0.6, to: dir.appendingPathComponent("\(name).png"))
            return
        }
        for (mode, appearance) in appearances {
            let scheme: ColorScheme = appearance == .darkAqua ? .dark : .light
            let root = size.map { AnyView(view.frame(width: $0.width, height: $0.height)) } ?? AnyView(view)
            let host = NSHostingView(rootView: root
                .background(Color(nsColor: .windowBackgroundColor))
                .environment(\.colorScheme, scheme)
                .environment(\.controlActiveState, .key))
            host.appearance = NSAppearance(named: appearance)
            let fitted = size ?? host.fittingSize
            if let expectWidth, abs(fitted.width - expectWidth) > 0.5 {
                print("snapshot: FAIL \(name) is \(fitted.width) pt wide, expected \(expectWidth)")
            }
            host.frame = CGRect(origin: .zero, size: fitted)
            capture(host, appearance: appearance, settle: 0.6,
                    to: dir.appendingPathComponent("\(name)-\(mode).png"))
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
        env.prefs.timeFormat = .system
        env.prefs.accentChoice = .teal
        env.prefs.todayBorder = true
        env.prefs.todayBackground = true
        env.prefs.todayBadge = true
        env.prefs.hourRange = .all
        env.prefs.appearance = .system
        env.prefs.workingTime = .standard
        env.prefs.shadeWeekends = true
        env.prefs.shadeOffHours = true
        model.span = TimeSpan.month(containing: today, indexer: env.indexer)
        model.pose(focus: nil, progress: 0)
        model.clearSelection()
        setHighlights([], env)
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
        case .hourHandles, .hourHandles12h:
            env.prefs.timeSlots = true
            env.prefs.hourRange = HourRange(start: 8, end: 20)
            if state == .hourHandles12h { env.prefs.timeFormat = .h12 }
        case .appearanceDarkForced:
            // Rendered by `renderForcedDark`, through the app's own `followAppearance()`.
            model.pose(focus: Double(today) + 0.5, progress: 1)
        case .workingTimeSlots:
            // Time slots over 06:00–22:00, work days Monday–Thursday so Friday reads as a day off too.
            env.prefs.timeSlots = true
            env.prefs.hourRange = HourRange(start: 6, end: 22)
            env.prefs.workingTime = WorkingTime(days: [2, 3, 4, 5], start: 570, end: 1050)
            model.span = TimeSpan(start: Double(today - 6), dayCount: 14)
        case .workingTimeTiles:
            env.prefs.timeSlots = true
            env.prefs.hourRange = HourRange(start: 6, end: 22)
        case .highlightsTimeline, .highlightsSlots, .highlightsTiles, .highlightsOpen:
            setHighlights(fixtureHighlights(today: today, env), env)
            if state == .highlightsOpen { model.pose(focus: Double(today - 1) + 0.5, progress: 1) }
            env.prefs.timeSlots = state == .highlightsSlots
            if state == .highlightsSlots { env.prefs.hourRange = HourRange(start: 6, end: 22) }
        case .highlightSelecting, .highlightSelectingTiles:
            setHighlights(fixtureHighlights(today: today, env), env)
            model.beginSelection(day: today + 5)
            model.extendSelection(to: today + 8)
            _ = model.endSelection()
        }
    }

    /// Replaces the user's highlights (the run's throwaway defaults suite).
    private static func setHighlights(_ list: [Highlight], _ env: AppEnvironment) {
        for h in env.prefs.highlights { env.prefs.removeHighlight(id: h.id) }
        for h in list { env.prefs.addHighlight(h) }
    }

    /// Made-up highlights around "today": two overlapping labelled ranges, a single labelled day, an
    /// unlabelled one (tint only).
    static func fixtureHighlights(today: Int, _ env: AppEnvironment) -> [Highlight] {
        func date(_ offset: Int) -> CalendarDate { CalendarDate(day: today + offset, indexer: env.indexer) }
        return [
            Highlight(label: "Sprint 42", color: .purple, start: date(-5), end: date(3)),
            Highlight(label: "Team offsite", color: .teal, start: date(2), end: date(4)),
            Highlight(label: "Mai's birthday", color: .pink, start: date(11), end: date(11)),
            Highlight(label: "", color: .yellow, start: date(14), end: date(15)),
        ]
    }

    /// Sets the appearance pref and applies it exactly as the app does (`followAppearance()` →
    /// `NSApp.appearance`), then lets the run loop settle.
    private static func applyForced(_ mode: AppearanceMode, _ env: AppEnvironment) {
        env.prefs.appearance = mode
        env.followAppearance()
        spin(0.3)
    }

    /// Appearance = Dark through the real path, whatever the system is: the renders set no appearance of their
    /// own, so they come out dark only if `NSApp.appearance` reaches the canvas and the SwiftUI content.
    private static func renderForcedDark(_ env: AppEnvironment, dir: URL) async {
        // Dark, and Light too: this Mac may already be in Dark Mode, where only Light proves anything.
        for mode in [AppearanceMode.dark, .light] { await renderForced(mode, env, dir: dir) }
    }

    private static func renderForced(_ mode: AppearanceMode, _ env: AppEnvironment, dir: URL) async {
        let name = "appearance-\(mode.rawValue)-forced"
        prepare(.appearanceDarkForced, env)
        await env.store.waitForLoads()
        applyForced(mode, env)
        renderTimeline(env, appearance: nil, to: dir.appendingPathComponent("\(name)-canvas.png"))
        let tuesday = env.timeline.today - 1
        if let event = env.store.dayEvents(tuesday).timed.first {
            let detail = EventDetail(event: event, calendars: env.store.calendars, indexer: env.indexer,
                                     timeString: TimelineData(model: env.timeline, store: env.store, prefs: env.prefs).timeString)
            renderSwiftUI(EventDetailView(detail: detail), appearance: nil,
                          to: dir.appendingPathComponent("\(name)-detail-popover.png"))
        }
        applyForced(.system, env)
    }

    /// The overview band over the canvas (timeline or tiles, by the view pref), like the window's content.
    private static func renderTimeline(_ env: AppEnvironment, appearance: NSAppearance.Name?, handles: Bool = false,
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

    private static func renderSwiftUI<V: View>(_ view: V, appearance: NSAppearance.Name?, to url: URL) {
        let hosting = NSHostingView(rootView: view.background(Color(nsColor: .windowBackgroundColor)))
        hosting.appearance = appearance.flatMap { NSAppearance(named: $0) }
        hosting.frame = CGRect(origin: .zero, size: hosting.fittingSize)
        capture(hosting, appearance: appearance, to: url)
    }

    /// `appearance` nil: the window has none of its own and inherits `NSApp.appearance` (the forced path).
    private static func capture(_ view: NSView, appearance: NSAppearance.Name?, settle: TimeInterval = 0.3,
                                to url: URL) {
        let window = SnapshotWindow(contentRect: view.frame, styleMask: [.borderless], backing: .buffered, defer: false)
        window.appearance = appearance.flatMap { NSAppearance(named: $0) }
        window.contentView = view
        RunLoop.current.run(until: Date().addingTimeInterval(settle))
        view.layoutSubtreeIfNeeded()
        guard let rep = view.bitmapImageRepForCachingDisplay(in: view.bounds) else { return }
        view.cacheDisplay(in: view.bounds, to: rep)
        try? rep.representation(using: .png, properties: [:])?.write(to: url)
        if appearance == nil { print("snapshot: \(url.lastPathComponent) effective appearance: \(view.effectiveAppearance.name.rawValue)") }
        print("snapshot: \(url.lastPathComponent) \(Int(view.bounds.width))×\(Int(view.bounds.height))")
        window.contentView = nil
    }
}

/// An offscreen window that says it is key and main, so controls draw active (accent-coloured selections and
/// prominent buttons) as they do in the frontmost window, not greyed out.
final class SnapshotWindow: NSWindow {
    override var isKeyWindow: Bool { true }
    override var isMainWindow: Bool { true }
    override var canBecomeKey: Bool { true }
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

// MARK: ZenTask tasks (made-up fixture feed; never the real file)

extension Snapshot {
    /// A fixture feed around "today" (Wed 2026-12-09): three lists (one without a colour), timed and all-day
    /// tasks, two done, one across several days.
    static func fixtureFeedJSON(calendar: Calendar, today: Date) -> String {
        func ms(_ dayOffset: Int, _ hour: Int = 0, _ minute: Int = 0) -> Int64 {
            let day = calendar.date(byAdding: .day, value: dayOffset, to: calendar.startOfDay(for: today)) ?? today
            let date = calendar.date(byAdding: DateComponents(hour: hour, minute: minute), to: day) ?? day
            return Int64(date.timeIntervalSince1970 * 1000)
        }
        func item(_ id: String, _ list: String, _ title: String, _ start: Int64, _ end: Int64, allDay: Bool = false,
                  done: Bool = false) -> String {
            #"{"id":"\#(id)","taskId":"\#(id)","listId":"\#(list)","title":"\#(title)","start":\#(start),"end":\#(end),"allDay":\#(allDay),"done":\#(done)}"#
        }
        let items = [
            item("t1", "inbox", "Send invoice", ms(-1, 11), ms(-1, 11, 30)),
            item("t2", "inbox", "Pay rent", ms(0, 9), ms(0, 9, 30), done: true),
            item("t3", "errands", "Book flights", ms(0, 15), ms(0, 15, 30)),
            item("t4", "errands", "Renew passport", ms(0), ms(1), allDay: true),
            item("t5", "inbox", "Call the dentist", ms(1, 14), ms(1, 14, 30)),
            item("t6", "reading", "Write chapter 3", ms(1), ms(4), allDay: true),
            item("t7", "inbox", "Water the plants", ms(2, 10), ms(2, 10, 30), done: true),
        ].joined(separator: ",")
        return ##"{"version":1,"generatedAt":1,"lists":[{"id":"inbox","name":"Inbox","color":"#5B5FE9"},{"id":"errands","name":"Errands","color":"#C2417D"},{"id":"reading","name":"Reading"}],"items":[\##(items)]}"##
    }

    /// The timeline with ZenTask tasks (stacked and with time slots), the hover card and details of a done
    /// task, and Settings → Calendars with its ZenTask section.
    static func renderZenTask(dir: URL) async {
        let now = FixtureEnvironment.now
        let feed = dir.appendingPathComponent("zentask-fixture-feed.json")
        try? fixtureFeedJSON(calendar: .current, today: now).write(to: feed, atomically: true, encoding: .utf8)
        let zen = ZenTaskSource(url: feed)
        zen.loadNow()
        let env = AppEnvironment(source: CombinedSource(base: FixtureSource(now: now), zentask: zen),
                                 defaults: CalSlideDefaults.store, reduceMotion: false, clock: { now })
        await env.store.waitForLoads()
        for (name, slots) in [("zentask-tasks", false), ("zentask-tasks-slots", true)] {
            prepare(.week, env)
            env.prefs.timeSlots = slots
            await env.store.waitForLoads()
            for (mode, appearance) in appearances {
                renderTimeline(env, appearance: appearance, to: dir.appendingPathComponent("\(name)-\(mode).png"))
            }
        }
        prepare(.monthStacked, env)
        await env.store.waitForLoads()
        let today = env.timeline.today
        let data = TimelineData(model: env.timeline, store: env.store, prefs: env.prefs)
        if let done = env.store.dayEvents(today).timed.first(where: \.isDone) {
            let detail = EventDetail(event: done, calendars: env.store.calendars, indexer: env.indexer,
                                     timeString: data.timeString)
            for (mode, appearance) in appearances {
                renderSwiftUI(EventDetailView(detail: detail), appearance: appearance,
                              to: dir.appendingPathComponent("zentask-detail-popover-\(mode).png"))
            }
        }
        let card = HoverCardContent(day: today, events: env.store.dayEvents(today), calendars: env.store.calendars,
                                    indexer: env.indexer, timeString: data.timeString)
        for (mode, appearance) in appearances {
            renderSwiftUI(HoverCardView(content: card), appearance: appearance,
                          to: dir.appendingPathComponent("zentask-hover-card-\(mode).png"))
        }
        let size = CGSize(width: ShellTokens.Size.settingsWidth, height: 700)
        let updater = Updater(app: .calSlide, matcher: .dmg,
                              settings: UserDefaultsUpdateSettings(defaults: CalSlideDefaults.store),
                              transport: UpToDateTransport())
        renderHosted(dir, "zentask-settings-calendars", size: size,
                     SettingsPreview(env: env, updater: updater, pane: .calendars))
        await renderDaySummaries(env, dir: dir)
    }

    /// The day summary sheet (a sheet can't render offscreen, so the view is laid out on its own): a busy work
    /// day with ZenTask tasks and a highlight, a day off, an empty day, and a month that hasn't loaded yet.
    private static func renderDaySummaries(_ env: AppEnvironment, dir: URL) async {
        prepare(.monthStacked, env)
        setHighlights(fixtureHighlights(today: env.timeline.today, env), env)
        await env.store.waitForLoads()
        let today = env.timeline.today
        func render(_ name: String, _ env: AppEnvironment, day: Int) {
            renderHosted(dir, name, size: Theme.Size.daySummary,
                         DaySummaryView(env: env, day: day).tint(env.prefs.accentChoice.color))
        }
        render("day-summary", env, day: today)
        // The same day at full height, to read the lists below the fold (scrolled away in the sheet).
        renderHosted(dir, "day-summary-full", size: CGSize(width: Theme.Size.daySummary.width, height: 900),
                     DaySummaryView(env: env, day: today, height: 900))
        render("day-summary-dayoff", env, day: today + 3)
        render("day-summary-loading", env, day: today + 600)
        // No events at all: a stub source in the granted state.
        let empty = AppEnvironment(source: StateSource(access: .granted, calendars: []),
                                   defaults: CalSlideDefaults.store, reduceMotion: false, clock: { FixtureEnvironment.now })
        empty.store.ensureLoaded(days: (today - 3)...(today + 10))
        await empty.store.waitForLoads()
        render("day-summary-empty", empty, day: today + 7)
        setHighlights([], env)
    }
}
