// UI/Snapshot.swift — `CALSLIDE_SNAPSHOT=<dir>`: renders the app's states offscreen on fixture calendars
// (now = 2026-12-09 10:30 local), light and dark, as <dir>/<state>-{light,dark}.png, then quits.
// Never touches the real calendars or the installed app. Task 10 adds the remaining states.
// `CALSLIDE_SNAPSHOT_WEEKNUMBERS=1` turns week numbers on for the run (they're off by default).
import AppKit
import CalSlideCore
import SwiftUI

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

        var isTiles: Bool { self == .tiles || self == .tilesSlide || self == .tilesSlots }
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
                renderTimeline(env, appearance: appearance, to: dir.appendingPathComponent("\(state.rawValue)-\(mode).png"))
            }
        }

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
    }

    private static func prepare(_ state: TimelineState, _ env: AppEnvironment) {
        let model = env.timeline
        let today = model.today
        model.setView(state.isTiles ? .tiles : .timeline)
        model.setInteraction(.slide)
        env.prefs.timeSlots = false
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
            let offset = (weekday - env.indexer.calendar.firstWeekday + 7) % 7
            model.span = TimeSpan(start: Double(today - offset), dayCount: 7)
        case .year:
            let year = env.indexer.calendar.component(.year, from: env.indexer.startOfDay(today))
            let jan1 = env.indexer.calendar.date(from: DateComponents(year: year, month: 1, day: 1)) ?? Date()
            let first = env.indexer.index(of: jan1)
            let next = env.indexer.calendar.date(from: DateComponents(year: year + 1, month: 1, day: 1)) ?? Date()
            model.span = TimeSpan(start: Double(first), dayCount: Double(env.indexer.index(of: next) - first))
        case .tiles:
            break
        case .tilesSlide, .tilesSlots:
            env.prefs.timeSlots = state == .tilesSlots
            let weeks = model.monthGrid.weeks
            if let row = weeks.firstIndex(where: { $0.contains(today) }), let col = weeks[row].firstIndex(of: today) {
                model.pose(focus: Double(col) + 0.5, row: Double(row) + 0.5, progress: 1)
            }
        }
    }

    /// The overview band over the canvas (timeline or tiles, by the view pref), like the window's content.
    private static func renderTimeline(_ env: AppEnvironment, appearance: NSAppearance.Name, to url: URL) {
        let size = contentSize
        let container = FlippedView(frame: CGRect(origin: .zero, size: size))
        let band = OverviewBand(model: env.timeline, store: env.store)
        band.frame = CGRect(x: 0, y: 0, width: size.width, height: Theme.Size.overview)
        let canvas = env.prefs.view == .tiles
            ? TilesCanvas(model: env.timeline, store: env.store, prefs: env.prefs)
            : TimelineCanvas(model: env.timeline, store: env.store, prefs: env.prefs)
        canvas.frame = CGRect(x: 0, y: Theme.Size.overview, width: size.width, height: size.height - Theme.Size.overview)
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

final class FlippedView: NSView {
    override var isFlipped: Bool { true }
}
