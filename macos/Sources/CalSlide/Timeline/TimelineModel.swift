// Timeline/TimelineModel.swift — the state of both views and their input rules: the visible span (zoom/pan),
// the month Tiles shows, the hovered and opened day, and the slide (focus + open progress) driven by a
// critically damped spring. No drawing here; the canvases read this and draw, the input layer turns NSEvents
// into these calls. Timeline slides along one axis (days); Tiles slides along two (the hovered tile's
// column and row), with the same spring, hover, selection and popover rules.
import CalSlideCore
import Foundation
import Observation

enum TimelineKey: Sendable {
    case left, right, today, zoomIn, zoomOut, escape
    /// Space / Return: the summary of the hovered or open day.
    case summary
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
    /// Tiles: sideways trackpad travel that turns the month (once per gesture).
    static let tilesSwipe = 60.0
    /// Precise scrolls without gesture phases (smooth-scrolling mouse drivers): a pause this long (seconds)
    /// ends a gesture.
    static let scrollIdle = 0.3
}

/// One animated value of the slide: a critically damped approach to `target` (exact step, no overshoot).
struct SpringValue: Equatable, Sendable {
    var value: Double
    var target: Double
    var velocity = 0.0

    init(_ value: Double) {
        self.value = value
        target = value
    }

    var isMoving: Bool { value != target }

    /// Straight to the target, at rest.
    mutating func settle() {
        value = target
        velocity = 0
    }

    /// Advances by `dt` with angular frequency `omega`; snaps to the target once within a hair of it.
    mutating func step(dt: Double, omega: Double, clampedTo bounds: ClosedRange<Double>? = nil) {
        let e = exp(-omega * dt)
        let x = value - target
        let c = velocity + omega * x
        let nx = (x + c * dt) * e, nv = (velocity - omega * c * dt) * e
        if abs(nx) < 0.001 && abs(nv) < 0.05 {
            settle()
            return
        }
        value = target + nx
        if let bounds { value = min(max(value, bounds.lowerBound), bounds.upperBound) }
        velocity = nv
    }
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

    /// The Timeline's visible window. Tiles shows the month containing its middle day (and moving the month
    /// moves it), so both views share the visible date and the Timeline comes back to its own span.
    var span: TimeSpan {
        didSet { if span != oldValue { spanChanged() } }
    }

    /// Centre of the day under the pointer (`day + 0.5`), nil when the pointer is outside.
    private(set) var hoverDay: Double?
    /// Click mode: the day whose hover card should show (the view adds the hover delay).
    private(set) var hoverCardDay: Int?
    /// Click mode: the day opened by a click.
    private(set) var openDay: Int?

    /// Days being selected by a drag across the day headers (Timeline) or date labels (Tiles), shown live in
    /// the accent; it stays until the highlight editor it opened closes.
    private(set) var selection: ClosedRange<Int>?
    @ObservationIgnored private var selectionAnchor: Int?

    /// The day whose summary sheet is open (nil = closed). The main window shows the sheet.
    private(set) var summaryDay: Int?
    /// Called after the summary opens (tests).
    @ObservationIgnored var onShowDaySummary: ((Int) -> Void)?

    /// Canvas size the last input was measured against.
    @ObservationIgnored var width: Double = 0
    @ObservationIgnored var height: Double = 0
    /// Event rectangles from the last drawn frame, for clicks.
    @ObservationIgnored var hitRegions: [HitRegion] = []

    /// The slide: focus along x (Timeline: a day's centre, `day + 0.5`; Tiles: a column's, `col + 0.5`),
    /// along y (Tiles only: `row + 0.5`), and the open progress. Frames come from the view's display link,
    /// so these aren't observed.
    @ObservationIgnored private var slideX: SpringValue?
    @ObservationIgnored private var slideY: SpringValue?
    @ObservationIgnored private var slideProgress = SpringValue(0)
    /// Slide: the last pointer position reported while the details held the slide still (nil inside = the
    /// pointer left the canvas). Replayed when the details close, whichever way they close.
    @ObservationIgnored private var heldHover: CGPoint??
    /// Tiles: sideways travel of the current trackpad gesture, and whether it already turned the month.
    @ObservationIgnored private var swipeTravel = 0.0
    @ObservationIgnored private var swipeTurned = false
    /// Time of the last phaseless precise scroll event, to find where its gesture ends.
    @ObservationIgnored private var lastPhaselessScroll: TimeInterval?
    @ObservationIgnored private var gridCache: (grid: MonthGrid, firstWeekday: Int, generation: Int)?
    /// The hour range a handle drag started with: y maps through it for the whole drag, so the range
    /// changing under the pointer doesn't feed back into the drag.
    @ObservationIgnored private var hourDragAnchor: (handle: HourHandle, range: HourRange)?
    /// Tiles: the first day of the month shown last, to close an opened tile when the month changes.
    @ObservationIgnored private var shownMonth: Int?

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

    var isTiles: Bool { prefs.view == .tiles }

    var today: Int { indexer.index(of: clock()) }

    /// Focus along x (see `slideX`), nil while nothing is open.
    var focus: Double? { slideX?.value }
    /// Tiles: focus along y, in rows.
    var focusRow: Double? { slideY?.value }
    var progress: Double { slideProgress.value }

    /// The event whose details popover is open (kept on the store, which drops it when the event goes).
    /// Clearing it releases a slide the details held still, at wherever the pointer went meanwhile (the
    /// popover can close itself with no pointer event following: its close button, an outside click, Esc).
    var selectedEventID: String? {
        get { calendars.selectedEventID }
        set {
            calendars.selectedEventID = newValue
            if newValue == nil, let held = heldHover {
                heldHover = nil
                hover(at: held, size: CGSize(width: width, height: height))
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
            guard isTiles else { return Int(focus.rounded(.down)) }
            let weeks = monthGrid.weeks
            guard let focusRow else { return nil }
            let row = Int(focusRow.rounded(.down)), col = Int(focus.rounded(.down))
            guard weeks.indices.contains(row), (0..<7).contains(col) else { return nil }
            return weeks[row][col]
        }
    }

    var isAnimating: Bool {
        slideProgress.isMoving || slideX?.isMoving == true || slideY?.isMoving == true
    }

    /// Width of the hour gutter at the canvas's leading edge: with time slots on, the Timeline's hour labels and
    /// handles have a column of their own there and the days start after it. 0 otherwise (Tiles has none).
    var gutter: Double { prefs.timeSlots && !isTiles ? Double(Theme.Size.hourGutter) : 0 }

    /// The days' columns in a canvas `width` wide, after the hour gutter.
    func columns(width: Double) -> [Column] {
        let gutter = gutter
        let columns = ColumnLayout.columns(span: span, width: daysWidth(width), focus: focus, progress: progress,
                                           openWidth: Double(Theme.Size.openDay), interaction: interaction)
        return gutter == 0 ? columns : columns.map { Column(day: $0.day, x: $0.x + gutter, width: $0.width) }
    }

    /// What the gutter leaves for the days.
    private func daysWidth(_ width: Double) -> Double { max(width - gutter, 1) }

    /// The day whose column (as laid out right now) contains `x`.
    func day(at x: Double, width: Double) -> Int? {
        guard width > 0, x >= gutter, x < width else { return nil }
        return columns(width: width).last { x >= $0.x }?.day
    }

    /// The span's middle day: the date both views keep.
    var middleDay: Int { Int((span.start + span.dayCount / 2).rounded(.down)) }

    /// The first day of the week in effect (Settings → General), 1 = Sunday … 7 = Saturday. The one
    /// `DayIndexer` keeps the system calendar; the grid and week numbers take this instead.
    var firstWeekday: Int { prefs.effectiveFirstWeekday(system: indexer.firstWeekday) }

    /// Tiles: the month containing the span's middle day, as weeks × 7.
    var monthGrid: MonthGrid {
        let middle = middleDay
        let weekStart = firstWeekday
        if let cache = gridCache, cache.firstWeekday == weekStart, cache.generation == indexer.generation,
           cache.grid.monthDays.contains(middle) {
            return cache.grid
        }
        let grid = MonthGrid.make(containing: middle, indexer: indexer, firstWeekday: weekStart)
        gridCache = (grid, weekStart, indexer.generation)
        return grid
    }

    /// What the view shows, for the overview band's outline: the span, or in Tiles the whole month.
    var visibleSpan: TimeSpan {
        guard isTiles else { return span }
        let days = monthGrid.monthDays
        return TimeSpan(start: Double(days.lowerBound), dayCount: Double(days.count))
    }

    /// Tiles: the grid's tiles as laid out right now in a canvas of `size`, below the weekday header.
    func tiles(size: CGSize) -> [Tile] {
        let header = Theme.Tiles.weekdayHeader
        let rect = CGRect(x: 0, y: header, width: size.width, height: max(size.height - header, 0))
        var focusPoint: (x: Double, y: Double)?
        if let x = focus, let y = focusRow { focusPoint = (x, y) }
        return TileLayout.tiles(grid: monthGrid, in: rect, focus: focusPoint, progress: progress,
                                openScale: Theme.Tiles.openScale, interaction: interaction)
    }

    /// Tiles: the tile (as laid out right now) under `point`.
    func tile(at point: CGPoint) -> Tile? {
        guard width > 0, height > 0 else { return nil }
        return tiles(size: CGSize(width: width, height: height)).last { $0.rect.contains(point) }
    }

    /// The window title: the month, the year(s) at year zoom, or both months when a short span crosses one
    /// (`SpanTitle`). Tiles: the month. Stored and set only when it changes, so the window (which shows it)
    /// isn't re-evaluated on every pan step.
    private(set) var title = ""

    /// The year the overview band shows: the year of the span's middle day.
    var overviewYear: Int {
        indexer.calendar.component(.year, from: indexer.startOfDay(middleDay))
    }

    // MARK: Input

    /// Scroll deltas in "page" convention (positive dx = later, positive dy = scroll down / zoom out), the
    /// way a browser reports them; `TimelineInput` converts AppKit's. `precise` = trackpad pixels, else
    /// wheel lines. Shift turns a wheel's vertical delta into a pan. Tiles: sideways turns the month, and
    /// zoom doesn't apply.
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
            if isTiles { swipe(dx, precise: precise) } else { pan(byPoints: dx, width: width) }
        } else if dy != 0 {
            zoom(by: exp(dy * Tuning.zoomPerPoint), at: x, width: width)
        }
    }

    /// Sorts a precise scroll event into gestures; true when it starts one (Tiles may then turn the month
    /// again, and the view drops its axis lock). A trackpad marks its gestures (`began`); a device that sends
    /// precise deltas with no phases at all (smooth-scrolling mouse drivers) starts one after a pause.
    /// Momentum and `changed` events never start one.
    func scrollGestureEvent(began: Bool, phaseless: Bool, at time: TimeInterval) -> Bool {
        var starts = began
        if phaseless {
            starts = starts || lastPhaselessScroll.map { time - $0 > Tuning.scrollIdle } ?? true
            lastPhaselessScroll = time
        }
        if starts {
            swipeTravel = 0
            swipeTurned = false
        }
        return starts
    }

    /// Pans by a horizontal pixel delta (positive = later days come in from the right).
    func pan(byPoints dx: Double, width: Double) {
        guard width > 0 else { return }
        span = span.panned(byDays: dx / (daysWidth(width) / span.dayCount))
        closeCards()
    }

    /// Pinch: positive magnification zooms in at the pointer.
    func magnify(_ m: Double, at x: Double, width: Double) {
        zoom(by: exp(-m), at: x, width: width)
    }

    /// Zooms at `x`. While a day is slid open the layout is warped, so `x / width` is not the date under
    /// the pointer: anchor on the open day's date instead, which keeps it (and the pointer on it) in place.
    /// Zoom belongs to the Timeline: Tiles ignores it.
    func zoom(by factor: Double, at x: Double, width: Double) {
        guard width > 0, !isTiles else { return }
        Usage.opened(.zoom)
        self.width = width
        span = span.zoomed(by: factor, anchor: zoomAnchor(default: max(x - gutter, 0) / daysWidth(width)))
        closeCards()
    }

    private func zoomAnchor(default linear: Double) -> Double {
        guard let focus, progress > 0 else { return linear }
        return (focus - span.start) / span.dayCount
    }

    func key(_ k: TimelineKey) {
        switch k {
        case .left:
            Usage.opened(.pageNavigation)
            if isTiles { turnMonth(-1) } else { span = span.paged(-1); closeCards() }
        case .right:
            Usage.opened(.pageNavigation)
            if isTiles { turnMonth(1) } else { span = span.paged(1); closeCards() }
        case .today: goToToday()
        case .zoomIn: zoomByKey(Tuning.keyZoom)
        case .zoomOut: zoomByKey(1 / Tuning.keyZoom)
        case .summary:
            // No open or hovered day (the pointer is off the canvas): the middle of what is shown, so the view
            // doesn't jump to today.
            showDaySummary(day: targetDay ?? middleDay)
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

    private func zoomByKey(_ factor: Double) {
        guard !isTiles else { return }
        Usage.opened(.zoom)
        span = span.zoomed(by: factor, anchor: zoomAnchor(default: 0.5))
        closeCards()
    }

    /// Timeline: today a third of the way in, like the prototype (some past for context, mostly what's
    /// coming). Tiles: today's month.
    func goToToday() {
        Usage.opened(.today)
        if isTiles {
            showMonth(containing: today)
            return
        }
        span = TimeSpan(start: Double(today) - (span.dayCount / 3).rounded(.down), dayCount: span.dayCount)
        closeCards()
    }

    /// Timeline only: the pointer moved to `x` (nil = left the canvas).
    func hover(x: Double?, width: Double) {
        hover(at: x.map { CGPoint(x: $0, y: 0) }, size: CGSize(width: width, height: height))
    }

    /// Pointer moved to `point` (nil = left the canvas). In Slide, the slide holds still while an event's
    /// details are open, so the popover stays attached to its event as the pointer heads for it.
    func hover(at point: CGPoint?, size: CGSize) {
        width = Double(size.width)
        height = Double(size.height)
        if interaction == .slide && selectedEventID != nil {
            heldHover = .some(point)
            return
        }
        heldHover = nil  // not frozen (the store may have cleared the selection itself): nothing to replay
        var target: (day: Int, x: Double, y: Double?)?
        if let point {
            if isTiles {
                // Over the weekday strip the pointer is on its column's first week, so the slide stays open.
                let inGrid = CGPoint(x: point.x, y: max(point.y, Theme.Tiles.weekdayHeader))
                target = tile(at: inGrid).map { ($0.day, Double($0.col) + 0.5, Double($0.row) + 0.5) }
            } else {
                target = day(at: Double(point.x), width: width).map { ($0, Double($0) + 0.5, nil) }
            }
        }
        guard let target else {
            hoverDay = nil
            hoverCardDay = nil
            if interaction == .slide { setProgressTarget(0) }
            return
        }
        let centre = Double(target.day) + 0.5
        if hoverDay != centre { hoverDay = centre }
        switch interaction {
        case .slide:
            if slideX == nil || progress == 0 {
                Usage.opened(.dayOpened)
                slideX = SpringValue(target.x)
                slideY = target.y.map { SpringValue($0) }
            }
            slideX?.target = target.x
            if let y = target.y {
                if slideY == nil { slideY = SpringValue(y) }
                slideY?.target = y
            }
            setProgressTarget(1)
            if reduceMotion {
                slideX?.settle()
                slideY?.settle()
            }
        case .click:
            let card = (target.day == openDay || selectedEventID != nil) ? nil : target.day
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
        guard interaction == .click else { return .none }
        let hitDay = isTiles ? tile(at: CGPoint(x: x, y: y))?.day : day(at: x, width: width)
        guard let day = hitDay else { return .none }
        setOpenDay(openDay == day ? nil : day)
        hoverCardDay = nil
        return .toggledDay(day)
    }

    /// Click or drag on the year band: centre the span on that point of `year` (0 = Jan 1, 1 = Dec 31).
    /// Tiles shows the month there.
    func overviewSelect(fraction: Double, year: Int) {
        let cal = indexer.calendar
        guard let jan1 = cal.date(from: DateComponents(year: year, month: 1, day: 1)),
              let next = cal.date(from: DateComponents(year: year + 1, month: 1, day: 1)) else { return }
        let first = Double(indexer.index(of: jan1))
        let days = Double(indexer.index(of: next)) - first
        let f = min(max(fraction, 0), 1 - 0.5 / days)
        Usage.opened(.yearBand)
        span = TimeSpan(start: first + f * days - span.dayCount / 2, dayCount: span.dayCount)
        closeCards()
    }

    // MARK: Day selection and the day summary hook

    /// A drag across day headers starts on `day`. Nothing is shown until the pointer reaches a second day, so
    /// a plain click on a date doesn't flash a selection.
    func beginSelection(day: Int) {
        selectionAnchor = day
        if selection != nil { selection = nil }
    }

    /// The drag reached `day`: the selection is the days between it and where the drag began (shown once it
    /// has more than one day).
    func extendSelection(to day: Int) {
        guard let anchor = selectionAnchor else { return }
        let range = min(anchor, day)...max(anchor, day)
        let shown: ClosedRange<Int>? = range.count > 1 ? range : nil
        if selection != shown { selection = shown }
    }

    /// The drag ended: the days it covered (just the start day for a click). The selection, if there is one,
    /// stays shown until `clearSelection`.
    @discardableResult
    func endSelection() -> ClosedRange<Int>? {
        defer { selectionAnchor = nil }
        return selection ?? selectionAnchor.map { $0...$0 }
    }

    /// Shows `range` as selected (the editor opened on it, from the menu).
    func setSelection(_ range: ClosedRange<Int>) {
        selectionAnchor = nil
        if selection != range { selection = range }
    }

    func clearSelection() {
        selectionAnchor = nil
        if selection != nil { selection = nil }
    }

    /// Opens the summary of `day` and makes sure the view shows it.
    func showDaySummary(day: Int) {
        Usage.opened(.daySummary)
        closeCards()
        summaryDay = day
        reveal(day)
        onShowDaySummary?(day)
    }

    /// ‹ / › in the sheet: the previous or next day; the view follows so the day stays visible.
    func moveSummary(by days: Int) {
        guard let day = summaryDay else { return }
        summaryDay = day + days
        reveal(day + days)
    }

    func closeSummary() {
        if summaryDay != nil { summaryDay = nil }
    }

    /// The day the keyboard acts on: the open one, else the one under the pointer (Space and the menu fall back to the middle of the visible span).
    var targetDay: Int? {
        if let openDay { return openDay }
        return hoverDay.map { Int($0.rounded(.down)) }
    }

    /// Brings `day` into view: Timeline recentres a span that doesn't contain it (same width, so zoom stays),
    /// Tiles shows its month. Loading the month follows from the span change.
    func reveal(_ day: Int) {
        if isTiles {
            if !monthGrid.monthDays.contains(day) { showMonth(containing: day) }
        } else if Double(day) < span.start || Double(day + 1) > span.end {
            span = span.centered(on: day)
        }
    }

    func setInteraction(_ interaction: Interaction) {
        if prefs.interaction != interaction { Usage.opened(.interactionMode) }
        prefs.interaction = interaction
        resetSlide()
    }

    /// Timeline ⇄ Tiles. Both keep the visible month: Tiles shows the month of the span's middle day, and
    /// the Timeline comes back to its own span (moved along if Tiles turned the month).
    func setView(_ view: ViewMode) {
        guard prefs.view != view else { return }
        Usage.opened(view == .tiles ? .viewTiles : .viewTimeline)
        closeCards()
        prefs.view = view
        resetSlide()
        shownMonth = nil
        spanChanged()
    }

    /// Sets the slide directly, without the spring (snapshots and the bench). `row`: Tiles only.
    func pose(focus: Double?, row: Double? = nil, progress: Double) {
        slideX = focus.map { SpringValue($0) }
        slideY = row.map { SpringValue($0) }
        slideProgress = SpringValue(progress)
    }

    /// Closes the details and the hover card (the things anchored to a spot that just moved).
    func closeCards() {
        if selectedEventID != nil { selectedEventID = nil }
        if hoverCardDay != nil { hoverCardDay = nil }
    }

    // MARK: Hour range (time slots)

    /// A hour-range handle dragged to `y`, measured from the top of the hour area `height` tall (the area
    /// that showed the range when the drag began). Whole hours, at least `HourRange.minimumHours`, 0…24.
    func dragHourHandle(_ which: HourHandle, toY y: Double, height: Double) {
        guard height > 0 else { return }
        if hourDragAnchor?.handle != which { hourDragAnchor = (which, prefs.hourRange) }
        guard let anchor = hourDragAnchor?.range else { return }
        let hour = Double(anchor.start) + y / height * Double(anchor.end - anchor.start)
        let moved = prefs.hourRange.moving(which, toHour: hour)
        if moved != prefs.hourRange { prefs.hourRange = moved }
    }

    /// The drag is over: the next one maps y through the range it starts with.
    func endHourDrag() {
        hourDragAnchor = nil
    }

    /// The View → Hour Range items: one end moved by whole hours.
    func nudgeHour(_ which: HourHandle, by hours: Int) {
        let moved = prefs.hourRange.nudged(which, by: hours)
        if moved != prefs.hourRange { prefs.hourRange = moved }
    }

    /// Double-click on a handle, or View → Hour Range → Reset: the whole day.
    func resetHourRange() {
        hourDragAnchor = nil
        if prefs.hourRange != .all { prefs.hourRange = .all }
    }

    // MARK: Tiles months

    private func turnMonth(_ direction: Int) {
        let days = monthGrid.monthDays
        showMonth(containing: direction < 0 ? days.lowerBound - 1 : days.upperBound + 1)
    }

    /// Moves the span by whole months so its middle day lands in the month containing `day` (centred on that
    /// month when the move overshoots, e.g. from Jan 31 into February).
    private func showMonth(containing day: Int) {
        let from = monthGrid.monthDays.lowerBound
        let to = TimeSpan.month(containing: day, indexer: indexer)
        var moved = span.panned(byDays: to.start - Double(from))
        let middle = Int((moved.start + moved.dayCount / 2).rounded(.down))
        if !(Int(to.start)..<Int(to.end)).contains(middle) {
            moved = TimeSpan(start: to.start + to.dayCount / 2 - moved.dayCount / 2, dayCount: moved.dayCount)
        }
        span = moved
        closeCards()
    }

    /// One month per trackpad swipe (its momentum included), one per wheel notch.
    private func swipe(_ dx: Double, precise: Bool) {
        guard precise else {
            turnMonth(dx > 0 ? 1 : -1)
            return
        }
        guard !swipeTurned else { return }
        swipeTravel += dx
        if abs(swipeTravel) >= Tuning.tilesSwipe {
            swipeTurned = true
            turnMonth(swipeTravel > 0 ? 1 : -1)
        }
    }

    // MARK: Animation

    /// Advances the spring by `dt` seconds. Returns true while still moving.
    @discardableResult
    func step(dt: Double) -> Bool {
        guard isAnimating else { return false }
        let dt = min(max(dt, 0), 0.05)
        let omega = Theme.Motion.settleRatio / Theme.Motion.slideResponse
        slideX?.step(dt: dt, omega: omega)
        slideY?.step(dt: dt, omega: omega)
        slideProgress.step(dt: dt, omega: omega, clampedTo: 0...1)
        if progress == 0 && slideProgress.target == 0 && interaction == .slide {
            slideX = nil
            slideY = nil
        }
        return isAnimating
    }

    private func setProgressTarget(_ target: Double) {
        slideProgress.target = target
        if reduceMotion {
            slideProgress.settle()
            slideX?.settle()
            slideY?.settle()
            if target == 0 {
                slideX = nil
                slideY = nil
            }
        }
    }

    /// Click mode opens and closes at once (the slide is Slide mode's motion).
    private func setOpenDay(_ day: Int?) {
        if day != nil { Usage.opened(.dayOpened) }
        var position: (x: Double, y: Double?)?
        if let day {
            if isTiles {
                if let at = monthGrid.position(of: day) { position = (Double(at.col) + 0.5, Double(at.row) + 0.5) }
            } else {
                position = (Double(day) + 0.5, nil)
            }
        }
        openDay = position == nil ? nil : day
        slideX = position.map { SpringValue($0.x) }
        slideY = position?.y.map { SpringValue($0) }
        slideProgress = SpringValue(position == nil ? 0 : 1)
    }

    /// The calendar date the view is centred on and the one the summary shows: read before the indexer changes
    /// zone, handed back to `calendarChanged` after.
    func visibleDates() -> (middle: CalendarDate, summary: CalendarDate?) {
        (CalendarDate(day: middleDay, indexer: indexer), summaryDay.map { CalendarDate(day: $0, indexer: indexer) })
    }

    /// The indexer switched calendar (time zone or locale): everything holding day indices is rebuilt around
    /// the dates the view showed, so the visible date stays. Same zoom; open days, slides and selections close.
    func calendarChanged(keeping dates: (middle: CalendarDate, summary: CalendarDate?)) {
        resetSlide()
        selectionAnchor = nil
        selection = nil
        gridCache = nil
        shownMonth = nil
        span = span.centered(on: dates.middle.dayIndex(indexer: indexer))
        summaryDay = dates.summary.map { $0.dayIndex(indexer: indexer) }
        spanChanged()
    }

    /// Back to nothing open (switching interaction or view).
    private func resetSlide() {
        openDay = nil
        hoverCardDay = nil
        heldHover = nil
        slideX = nil
        slideY = nil
        slideProgress = SpringValue(0)
    }

    private func spanChanged() {
        let newTitle = SpanTitle.make(span: span, isTiles: isTiles, indexer: indexer)
        if newTitle != title { title = newTitle }
        if isTiles {
            let grid = monthGrid
            let first = grid.weeks.first?.first ?? grid.monthDays.lowerBound
            let last = grid.weeks.last?.last ?? grid.monthDays.upperBound
            calendars.ensureLoaded(days: first...last)
            if shownMonth != grid.monthDays.lowerBound {
                // The grid moved under the opened tile: a new month starts closed.
                if shownMonth != nil && openDay != nil { setOpenDay(nil) }
                shownMonth = grid.monthDays.lowerBound
            }
        } else {
            calendars.ensureLoaded(days: span.visibleDays)
        }
        calendars.ensureYearLoaded(overviewYear)
    }
}
