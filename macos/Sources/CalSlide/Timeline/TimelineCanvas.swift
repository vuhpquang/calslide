// Timeline/TimelineCanvas.swift — the one view that draws the timeline: header, all-day rows and events in
// a single pass from the model's `[Column]`. Redraws when anything it reads changes (Observation), runs a
// display link only while the slide is moving, and owns the hover card and the details popover.
import AppKit
import CalSlideCore
import Observation

@MainActor
final class TimelineCanvas: NSView {
    let model: TimelineModel
    let calendars: CalendarStore
    let prefs: Prefs
    let data: TimelineData
    let renderer = TimelineRenderer()
    let hoverCard = HoverCardController()
    let details = EventDetailPopover()

    /// Last pointer position inside the view (nil when outside).
    var pointer: CGPoint?
    /// Trackpad scroll gestures stay on the axis they started on (pan or zoom).
    var scrollAxis: ScrollAxis?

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
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) is not used") }

    override var isFlipped: Bool { true }
    override var acceptsFirstResponder: Bool { true }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        minuteTimer?.invalidate()
        minuteTimer = nil
        guard window != nil else {
            stopAnimating()
            return
        }
        window?.makeFirstResponder(self)
        // The now line and "today" move with the clock.
        let timer = Timer(timeInterval: 60, repeats: true) { [weak self] _ in
            Task { @MainActor [weak self] in self?.needsDisplay = true }
        }
        RunLoop.main.add(timer, forMode: .common)
        minuteTimer = timer
    }

    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        needsDisplay = true
    }

    override func setFrameSize(_ newSize: NSSize) {
        super.setFrameSize(newSize)
        model.width = Double(newSize.width)
    }

    // MARK: Drawing

    override func draw(_ dirtyRect: NSRect) {
        guard let ctx = NSGraphicsContext.current?.cgContext else { return }
        render(in: ctx)
    }

    /// One frame: build the snapshot, draw it, keep the hit regions for clicks.
    func render(in ctx: CGContext) {
        let palette = TimelinePalette.resolve(for: effectiveAppearance)
        let frame = data.frame(size: bounds.size, text: renderer.text)
        model.hitRegions = renderer.draw(frame, palette: palette, in: ctx)
    }

    // MARK: State → view

    /// Re-arms after every change: whatever the frame reads, a change marks the view dirty.
    private func observe() {
        withObservationTracking {
            _ = model.span
            _ = model.focus
            _ = model.progress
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
        } onChange: { [weak self] in
            Task { @MainActor [weak self] in
                guard let self else { return }
                self.stateChanged()
                self.observe()
            }
        }
    }

    func stateChanged() {
        needsDisplay = true
        syncPopovers()
        startAnimatingIfNeeded()
    }

    private func syncPopovers() {
        // Details.
        let selected = calendars.selectedEventID
        if selected != details.eventID {
            if let selected, let event = calendars.event(selected), window != nil {
                let rect = model.hitRegions.last(where: { $0.eventID == selected })?.rect
                    ?? CGRect(origin: pointer ?? CGPoint(x: bounds.midX, y: bounds.midY), size: CGSize(width: 1, height: 1))
                details.show(EventDetail(event: event, calendars: calendars.calendars, indexer: model.indexer,
                                         timeString: data.timeString),
                             id: selected, relativeTo: rect, of: self)
            } else {
                details.close()
            }
        }
        // Hover card (Click mode), after the hover delay.
        if let day = model.hoverCardDay, model.interaction == .click, window != nil {
            if hoverCard.day != day {
                let column = model.columns(width: Double(bounds.width)).first { $0.day == day }
                let y = pointer?.y ?? bounds.midY
                let rect = CGRect(x: column?.x ?? 0, y: y - 10, width: column?.width ?? 1, height: 20)
                hoverCard.show(day: day, after: Theme.Motion.hoverDelay, relativeTo: rect, of: self) { [weak self] in
                    self?.hoverContent(day)
                }
            }
        } else {
            hoverCard.hide()
        }
    }

    func hoverContent(_ day: Int) -> HoverCardContent {
        HoverCardContent(day: day, events: calendars.dayEvents(day), calendars: calendars.calendars,
                         indexer: model.indexer, timeString: data.timeString)
    }

    // MARK: Animation

    func startAnimatingIfNeeded() {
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
