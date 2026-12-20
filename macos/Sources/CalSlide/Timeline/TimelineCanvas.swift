// Timeline/TimelineCanvas.swift — the one view that draws the timeline: header, all-day rows and events in
// a single pass from the model's `[Column]`. Redraws when anything it reads changes (Observation), runs a
// display link only while the slide is moving, and owns the hover card and the details popover. `TilesCanvas`
// is this canvas drawing the month grid instead: same input, slide, popovers and caches.
import AppKit
import CalSlideCore
import Observation

@MainActor
class TimelineCanvas: NSView {
    let model: TimelineModel
    let calendars: CalendarStore
    let prefs: Prefs
    let data: TimelineData
    let renderer = TimelineRenderer()
    let hoverCard = HoverCardController()
    let details = EventDetailPopover()
    let highlightEditor = HighlightEditorController()
    /// A drag across day headers / date labels is selecting days (the model holds the range).
    var selecting = false

    /// Last pointer position inside the view (nil when outside).
    var pointer: CGPoint?
    /// Trackpad scroll gestures stay on the axis they started on (pan or zoom).
    var scrollAxis: ScrollAxis?

    /// The time of the last mouse-down on the canvas (pairs a mouse-up with the click that dismissed details).
    var lastMouseDown: TimeInterval = 0
    /// The pointer is in the hour gutter: the hour-range handles show (time slots on).
    var pointerInHourGutter = false
    /// A handle being dragged, with the hour area as it was when the drag began (y maps through it).
    var hourDrag: (handle: HourHandle, area: HourArea)?
    /// The current mouse-down landed on a handle: its mouse-up is not a click on the canvas.
    var mouseDownOnHandle = false

    /// Whether this frame draws the hour-range handles.
    var showsHourHandles: Bool { prefs.timeSlots && (hourDrag != nil || pointerInHourGutter) }
    /// Set by Observation; the next display pass syncs popovers and re-arms tracking.
    private var stateDirty = false
    private var cachedPalette: (name: NSAppearance.Name, accent: AccentChoice, palette: TimelinePalette)?
    private var link: CADisplayLink?
    private var lastTimestamp: CFTimeInterval?
    private var minuteTimer: Timer?

    init(model: TimelineModel, store: CalendarStore, prefs: Prefs) {
        self.model = model
        self.calendars = store
        self.prefs = prefs
        self.data = TimelineData(model: model, store: store, prefs: prefs)
        super.init(frame: .zero)
        wantsLayer = true
        layerContentsRedrawPolicy = .onSetNeedsDisplay
        setAccessibilityRole(.group)
        setAccessibilityLabel(String(localized: "Timeline"))
        details.onClose = { [weak self] id in
            guard let self, self.model.selectedEventID == id else { return }
            self.model.selectedEventID = nil
        }
        observe()
        NotificationCenter.default.addObserver(self, selector: #selector(systemColorsChanged),
                                               name: NSColor.systemColorsDidChangeNotification, object: nil)
    }

    /// The system accent (or another system colour) changed in System Settings.
    @objc private func systemColorsChanged() {
        AccentState.shared.refreshSystem()
        cachedPalette = nil
        needsDisplay = true
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) is not used") }

    override var isFlipped: Bool { true }
    override var acceptsFirstResponder: Bool { true }

    /// The window showing the canvas (the main window), for shortcuts that only apply there.
    static weak var canvasWindow: NSWindow?
    /// The canvas on screen (the latest to join the window): the View menu's Highlight Day… goes to it.
    static weak var current: TimelineCanvas?

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        if let window {
            Self.canvasWindow = window
            Self.current = self
        }
        minuteTimer?.invalidate()
        minuteTimer = nil
        guard window != nil else {
            stopAnimating()
            return
        }
        window?.makeFirstResponder(self)
        // The now line and "today" move with the clock.
        let timer = Timer(timeInterval: 60, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.needsDisplay = true }
        }
        RunLoop.main.add(timer, forMode: .common)
        minuteTimer = timer
    }

    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        cachedPalette = nil
        needsDisplay = true
    }

    /// The palette for the current appearance and accent, resolved once per pair (not per frame).
    var palette: TimelinePalette {
        let name = effectiveAppearance.name
        let accent = Theme.accentChoice
        if let cached = cachedPalette, cached.name == name, cached.accent == accent { return cached.palette }
        let resolved = TimelinePalette.resolve(for: effectiveAppearance)
        cachedPalette = (name, accent, resolved)
        return resolved
    }

    override func setFrameSize(_ newSize: NSSize) {
        let resized = newSize != frame.size
        super.setFrameSize(newSize)
        model.width = Double(newSize.width)
        model.height = Double(newSize.height)
        // `.onSetNeedsDisplay` doesn't redraw on resize (window resize, the sidebar opening or closing).
        if resized { needsDisplay = true }
    }

    // MARK: Drawing

    override func viewWillDraw() {
        super.viewWillDraw()
        applyStateChange()
    }

    override func draw(_ dirtyRect: NSRect) {
        if stateDirty {  // viewWillDraw didn't run for this pass: sync right after it instead
            DispatchQueue.main.async { [weak self] in self?.applyStateChange() }
        }
        guard let ctx = NSGraphicsContext.current?.cgContext else { return }
        render(in: ctx)
    }

    /// One frame: build the snapshot, draw it, keep the hit regions for clicks.
    func render(in ctx: CGContext) {
        var frame = data.frame(size: bounds.size, text: renderer.text)
        frame.showHourHandles = showsHourHandles
        model.hitRegions = renderer.draw(frame, palette: palette, in: ctx)
    }

    // MARK: State → view

    /// Whatever the frame reads, a change marks the view dirty. No allocation per change: the flag is
    /// handled (popovers synced, tracking re-armed) in the next display pass. The slide's own frames come
    /// from the display link, so focus and progress aren't tracked here.
    private func observe() {
        withObservationTracking {
            _ = model.span
            _ = model.openDay
            _ = model.hoverCardDay
            _ = calendars.revision
            _ = calendars.selectedEventID
            _ = prefs.timeSlots
            _ = prefs.interaction
            _ = prefs.weekNumbers
            _ = prefs.hourStart
            _ = prefs.hourEnd
            _ = prefs.hiddenCalendars
            _ = prefs.accent
            _ = prefs.todayBorder
            _ = prefs.todayBackground
            _ = prefs.todayBadge
            _ = prefs.shadeWeekends
            _ = prefs.workDays
            _ = prefs.workStart
            _ = prefs.workEnd
            _ = prefs.shadeOffHours
            _ = prefs.firstWeekday
            _ = prefs.timeFormat
            _ = prefs.highlights
            _ = model.selection
        } onChange: { [weak self] in
            MainActor.assumeIsolated {
                self?.stateDirty = true
                self?.needsDisplay = true
            }
        }
    }

    private func applyStateChange() {
        guard stateDirty else { return }
        stateDirty = false
        observe()
        syncPopovers()
        startAnimatingIfNeeded()
    }

    private func syncPopovers() {
        // Details.
        let selected = calendars.selectedEventID
        if selected != details.eventID {
            if let selected, let event = calendars.event(selected), window != nil {
                Usage.opened(.eventDetails)
                let rect = model.hitRegions.last(where: { $0.eventID == selected })?.rect
                    ?? CGRect(origin: pointer ?? CGPoint(x: bounds.midX, y: bounds.midY),
                              size: CGSize(width: Theme.Size.gridLine, height: Theme.Size.gridLine))
                details.show(EventDetail(event: event, calendars: calendars.calendars, indexer: model.indexer,
                                         timeString: data.timeString),
                             id: selected, relativeTo: rect, of: self)
            } else {
                details.close()
                refreshHover()  // the slide held still while the details were open
            }
        }
        // Hover card (Click mode), after the hover delay.
        if let day = model.hoverCardDay, model.interaction == .click, window != nil {
            if hoverCard.day != day {
                hoverCard.show(day: day, after: Theme.Motion.hoverDelay, relativeTo: hoverAnchor(day), of: self) { [weak self] in
                    self?.hoverContent(day)
                }
            }
        } else {
            hoverCard.hide()
        }
    }

    /// Where the hover card points: a strip of the day's column at the pointer's height.
    func hoverAnchor(_ day: Int) -> CGRect {
        let column = model.columns(width: Double(bounds.width)).first { $0.day == day }
        let y = pointer?.y ?? bounds.midY
        return CGRect(x: column?.x ?? 0, y: y - Theme.Size.hoverAnchor / 2,
                      width: column?.width ?? Theme.Size.gridLine, height: Theme.Size.hoverAnchor)
    }

    func hoverContent(_ day: Int) -> HoverCardContent {
        HoverCardContent(day: day, events: calendars.dayEvents(day), calendars: calendars.calendars,
                         indexer: model.indexer, timeString: data.timeString)
    }

    // MARK: Animation

    /// After input: redraw (Reduce Motion jumps straight to the end state) and run the display link while
    /// the slide moves.
    func startAnimatingIfNeeded() {
        needsDisplay = true
        guard model.isAnimating, link == nil, window != nil else { return }
        let l = displayLink(target: self, selector: #selector(tick(_:)))
        l.add(to: .main, forMode: .common)
        link = l
        lastTimestamp = nil
    }

    private func stopAnimating() {
        link?.invalidate()
        link = nil
        lastTimestamp = nil
    }

    @objc private func tick(_ link: CADisplayLink) {
        let dt = lastTimestamp.map { link.timestamp - $0 } ?? (link.targetTimestamp - link.timestamp)
        lastTimestamp = link.timestamp
        let moving = model.step(dt: dt)
        needsDisplay = true
        if !moving { stopAnimating() }
    }
}
