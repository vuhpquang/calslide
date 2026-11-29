// Timeline/TimelineModel.swift — the timeline's state and its input rules: the visible span (zoom/pan),
// the hovered and opened day, and the slide (focus + open progress) driven by a critically damped spring.
// No drawing here; the canvas reads this and draws, the input layer turns NSEvents into these calls.
import CalSlideCore
import Foundation
import Observation

enum TimelineKey: Sendable {
    case left, right, today, zoomIn, zoomOut, escape
}

enum ClickResult: Equatable, Sendable {
    case none
    case toggledDay(Int)
    case event(String)
}

/// Where an event was drawn last frame, in canvas coordinates (top-left origin).
struct HitRegion: Equatable, Sendable {
    let rect: CGRect
    let eventID: String
}

/// Input feel (not design tokens): how far a wheel line, a scroll point and a key press move or zoom.
enum Tuning {
    /// Points per wheel line (non-precise scroll), like a browser's line height.
    static let wheelLine = 40.0
    /// Zoom factor per scrolled point: `exp(dy × this)`; ~10 % per wheel notch.
    static let zoomPerPoint = 0.0025
    /// `+` zooms to this share of the span, `−` by its inverse.
    static let keyZoom = 0.8
}

@MainActor
@Observable
final class TimelineModel {
    @ObservationIgnored let indexer: DayIndexer
    @ObservationIgnored let prefs: Prefs
    @ObservationIgnored let calendars: CalendarStore
    /// Reduce Motion: the slide jumps to its end state.
    @ObservationIgnored var reduceMotion: Bool
    @ObservationIgnored let clock: () -> Date

    /// The visible window. Changing it asks the store for the days around it and the overview's year.
    var span: TimeSpan {
        didSet { if span != oldValue { spanChanged() } }
    }

    /// Centre of the day under the pointer (`day + 0.5`), nil when the pointer is outside.
    private(set) var hoverDay: Double?
    /// Click mode: the day whose hover card should show (the view adds the hover delay).
    private(set) var hoverCardDay: Int?
    /// Click mode: the day opened by a click.
    private(set) var openDay: Int?
    /// Animated layout inputs for `ColumnLayout`.
    private(set) var focus: Double?
    private(set) var progress: Double = 0

    /// Canvas width the last input was measured against.
    @ObservationIgnored var width: Double = 0
    /// Event rectangles from the last drawn frame, for clicks.
    @ObservationIgnored var hitRegions: [HitRegion] = []

    /// Slide: the last pointer position reported while the details held the slide still (nil inside = the
    /// pointer left the canvas). Replayed when the details close, whichever way they close.
    @ObservationIgnored private var heldHover: Double??
    @ObservationIgnored private var focusTarget: Double?
    @ObservationIgnored private var progressTarget: Double = 0
    @ObservationIgnored private var focusVelocity = 0.0
    @ObservationIgnored private var progressVelocity = 0.0

    init(indexer: DayIndexer, prefs: Prefs, store: CalendarStore,
         reduceMotion: Bool, clock: @escaping () -> Date = { Date() }) {
        self.indexer = indexer
        self.prefs = prefs
        self.calendars = store
        self.reduceMotion = reduceMotion
        self.clock = clock
        span = prefs.initialSpan(indexer: indexer, today: clock())
        spanChanged()
    }

    // MARK: Derived

    var interaction: Interaction { prefs.interaction }

    var today: Int { indexer.index(of: clock()) }

    /// The event whose details popover is open (kept on the store, which drops it when the event goes).
    /// Clearing it releases a slide the details held still, at wherever the pointer went meanwhile (the
    /// popover can close itself with no pointer event following: its close button, an outside click, Esc).
    var selectedEventID: String? {
        get { calendars.selectedEventID }
        set {
            calendars.selectedEventID = newValue
            if newValue == nil, let held = heldHover {
                heldHover = nil
                hover(x: held, width: width)
            }
        }
    }

    /// The day drawn as the open agenda card: the opened day (Click) or the focused day once the slide is
    /// more than half open (Slide).
    var cardDay: Int? {
        switch interaction {
        case .click: return openDay
        case .slide:
            guard let focus, progress > 0.5 else { return nil }
            return Int(focus.rounded(.down))
        }
    }

    var isAnimating: Bool {
        if progress != progressTarget { return true }
        if let focus, let focusTarget, focus != focusTarget { return true }
        return false
    }

    func columns(width: Double) -> [Column] {
        ColumnLayout.columns(span: span, width: width, focus: focus, progress: progress,
                             openWidth: Double(Theme.Size.openDay), interaction: interaction)
    }

    /// The day whose column (as laid out right now) contains `x`.
    func day(at x: Double, width: Double) -> Int? {
        guard width > 0, x >= 0, x < width else { return nil }
        return columns(width: width).last { x >= $0.x }?.day
    }

    /// "December 2026" for spans up to ~4 months, "2026" (or "2026–2027") beyond.
    var title: String {
        let middle = indexer.startOfDay(Int((span.start + span.dayCount / 2).rounded(.down)))
        if span.dayCount > 120 {
            let first = indexer.calendar.component(.year, from: indexer.startOfDay(Int(span.start.rounded(.down))))
            let last = indexer.calendar.component(.year, from: indexer.startOfDay(Int((span.end - 0.001).rounded(.down))))
            return first == last ? String(first) : "\(first)–\(last)"
        }
        let style = Date.FormatStyle(calendar: indexer.calendar, timeZone: indexer.calendar.timeZone)
            .month(.wide).year()
        return middle.formatted(style)
    }

    /// The year the overview band shows: the year of the span's middle day.
    var overviewYear: Int {
        indexer.calendar.component(.year, from: indexer.startOfDay(Int((span.start + span.dayCount / 2).rounded(.down))))
    }

    // MARK: Input

    /// Scroll deltas in "page" convention (positive dx = later, positive dy = scroll down / zoom out), the
    /// way a browser reports them; `TimelineInput` converts AppKit's. `precise` = trackpad pixels, else
    /// wheel lines. Shift turns a wheel's vertical delta into a pan.
    func scroll(dx rawDX: Double, dy rawDY: Double, at x: Double, width: Double, precise: Bool, shift: Bool = false) {
        guard width > 0 else { return }
        self.width = width
        let scale = precise ? 1 : Tuning.wheelLine
        var dx = rawDX * scale, dy = rawDY * scale
        if shift, dx == 0 {
            dx = dy
            dy = 0
        }
        if abs(dx) > abs(dy) {
            pan(byPoints: dx, width: width)
        } else if dy != 0 {
            zoom(by: exp(dy * Tuning.zoomPerPoint), at: x, width: width)
        }
    }

    /// Pans by a horizontal pixel delta (positive = later days come in from the right).
    func pan(byPoints dx: Double, width: Double) {
        guard width > 0 else { return }
        span = span.panned(byDays: dx / (width / span.dayCount))
        closeCards()
    }

    /// Pinch: positive magnification zooms in at the pointer.
    func magnify(_ m: Double, at x: Double, width: Double) {
        zoom(by: exp(-m), at: x, width: width)
    }

    /// Zooms at `x`. While a day is slid open the layout is warped, so `x / width` is not the date under
    /// the pointer: anchor on the open day's date instead, which keeps it (and the pointer on it) in place.
    func zoom(by factor: Double, at x: Double, width: Double) {
        guard width > 0 else { return }
        self.width = width
        span = span.zoomed(by: factor, anchor: zoomAnchor(default: x / width))
        closeCards()
    }

    private func zoomAnchor(default linear: Double) -> Double {
        guard let focus, progress > 0 else { return linear }
        return (focus - span.start) / span.dayCount
    }

    func key(_ k: TimelineKey) {
        switch k {
        case .left: span = span.paged(-1); closeCards()
        case .right: span = span.paged(1); closeCards()
        case .today: goToToday()
        case .zoomIn: span = span.zoomed(by: Tuning.keyZoom, anchor: zoomAnchor(default: 0.5)); closeCards()
        case .zoomOut: span = span.zoomed(by: 1 / Tuning.keyZoom, anchor: zoomAnchor(default: 0.5)); closeCards()
        case .escape:
            if selectedEventID != nil {
                selectedEventID = nil
            } else if openDay != nil {
                setOpenDay(nil)
            } else {
                hoverCardDay = nil
            }
        }
    }

    /// Today a third of the way in, like the prototype: some past for context, mostly what's coming.
    func goToToday() {
        span = TimeSpan(start: Double(today) - (span.dayCount / 3).rounded(.down), dayCount: span.dayCount)
        closeCards()
    }

    /// Pointer moved to `x` (nil = left the canvas). In Slide, the slide holds still while an event's
    /// details are open, so the popover stays attached to its event as the pointer heads for it.
    func hover(x: Double?, width: Double) {
        self.width = width
        if interaction == .slide && selectedEventID != nil {
            heldHover = .some(x)
            return
        }
        guard let x, let day = day(at: x, width: width) else {
            hoverDay = nil
            hoverCardDay = nil
            if interaction == .slide { setProgressTarget(0) }
            return
        }
        let centre = Double(day) + 0.5
        if hoverDay != centre { hoverDay = centre }
        switch interaction {
        case .slide:
            if focus == nil || progress == 0 { focus = centre; focusVelocity = 0 }
            focusTarget = centre
            setProgressTarget(1)
            if reduceMotion { focus = centre }
        case .click:
            let card = (day == openDay || selectedEventID != nil) ? nil : day
            if hoverCardDay != card { hoverCardDay = card }
        }
    }

    func click(x: Double, y: Double) -> ClickResult {
        if let hit = hitRegions.last(where: { $0.rect.contains(CGPoint(x: x, y: y)) }) {
            hoverCardDay = nil
            selectedEventID = hit.eventID
            return .event(hit.eventID)
        }
        if selectedEventID != nil {
            // The click that dismisses the details does only that.
            selectedEventID = nil
            return .none
        }
        guard interaction == .click, let day = day(at: x, width: width) else { return .none }
        setOpenDay(openDay == day ? nil : day)
        hoverCardDay = nil
        return .toggledDay(day)
    }

    /// Click or drag on the year band: centre the span on that point of `year` (0 = Jan 1, 1 = Dec 31).
    func overviewSelect(fraction: Double, year: Int) {
        let cal = indexer.calendar
        guard let jan1 = cal.date(from: DateComponents(year: year, month: 1, day: 1)),
              let next = cal.date(from: DateComponents(year: year + 1, month: 1, day: 1)) else { return }
        let first = Double(indexer.index(of: jan1))
        let days = Double(indexer.index(of: next)) - first
        let f = min(max(fraction, 0), 1 - 0.5 / days)
        span = TimeSpan(start: first + f * days - span.dayCount / 2, dayCount: span.dayCount)
        closeCards()
    }

    func setInteraction(_ interaction: Interaction) {
        prefs.interaction = interaction
        heldHover = nil
        openDay = nil
        hoverCardDay = nil
        focus = nil
        focusTarget = nil
        progress = 0
        progressTarget = 0
        focusVelocity = 0
        progressVelocity = 0
    }

    /// Sets the slide directly, without the spring (snapshots and the bench).
    func pose(focus: Double?, progress: Double) {
        self.focus = focus
        focusTarget = focus
        self.progress = progress
        progressTarget = progress
        focusVelocity = 0
        progressVelocity = 0
    }

    /// Closes the details and the hover card (the things anchored to a spot that just moved).
    func closeCards() {
        if selectedEventID != nil { selectedEventID = nil }
        if hoverCardDay != nil { hoverCardDay = nil }
    }

    // MARK: Animation

    /// Advances the spring by `dt` seconds. Returns true while still moving.
    @discardableResult
    func step(dt: Double) -> Bool {
        guard isAnimating else { return false }
        let dt = min(max(dt, 0), 0.05)
        let omega = Theme.Motion.settleRatio / Theme.Motion.slideResponse
        if let target = focusTarget, let current = focus {
            let (x, v) = Self.spring(current - target, focusVelocity, omega, dt)
            if abs(x) < 0.001 && abs(v) < 0.05 {
                focus = target
                focusVelocity = 0
            } else {
                focus = target + x
                focusVelocity = v
            }
        }
        let (x, v) = Self.spring(progress - progressTarget, progressVelocity, omega, dt)
        if abs(x) < 0.001 && abs(v) < 0.05 {
            progress = progressTarget
            progressVelocity = 0
        } else {
            progress = min(max(progressTarget + x, 0), 1)
            progressVelocity = v
        }
        if progress == 0 && progressTarget == 0 && interaction == .slide {
            focus = nil
            focusTarget = nil
            focusVelocity = 0
        }
        return isAnimating
    }

    /// Exact step of a critically damped spring: offset `x` from the target, velocity `v`.
    private static func spring(_ x: Double, _ v: Double, _ omega: Double, _ dt: Double) -> (Double, Double) {
        let e = exp(-omega * dt)
        let c = v + omega * x
        return ((x + c * dt) * e, (v - omega * c * dt) * e)
    }

    private func setProgressTarget(_ target: Double) {
        progressTarget = target
        if reduceMotion {
            progress = target
            progressVelocity = 0
            if let focusTarget { focus = focusTarget }
            if target == 0 {
                focus = nil
                focusTarget = nil
            }
        }
    }

    /// Click mode opens and closes at once (the slide is Slide mode's motion).
    private func setOpenDay(_ day: Int?) {
        openDay = day
        focus = day.map { Double($0) + 0.5 }
        focusTarget = focus
        progress = day == nil ? 0 : 1
        progressTarget = progress
        focusVelocity = 0
        progressVelocity = 0
    }

    private func spanChanged() {
        calendars.ensureLoaded(days: span.visibleDays)
        calendars.ensureYearLoaded(overviewYear)
    }
}
