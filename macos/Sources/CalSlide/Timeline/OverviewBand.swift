// Timeline/OverviewBand.swift — the year overview band (DESIGN.md §5): one bar per day of the year by busy
// hours, an all-day mark under days with an all-day event, month labels, today's tick and the visible span
// outlined in the accent (in Tiles, the month shown). Click or drag centres the span there.
import AppKit
import CalSlideCore
import Observation
import SwiftUI

@MainActor
final class OverviewBand: NSView {
    let model: TimelineModel
    let calendars: CalendarStore
    private let text = TextCache()

    /// Busy hours and all-day colours of the shown year, per store revision.
    private var cacheKey: (year: Int, revision: Int)?
    private var busy: [Double] = []
    private var allDay: [CGColor?] = []
    /// The user's highlights as last drawn and the lookup built from them.
    private var highlightsRevision = -1
    private var indexerGeneration = 0
    /// The nine highlight colours as the band draws them (mark and wash), per appearance.
    private var bandColors: (dark: Bool, colors: [HighlightColor: (mark: CGColor, wash: CGColor)])?
    private var highlightIndex = HighlightIndex.empty
    /// The year a drag started in, so the band doesn't switch years under the pointer.
    private var dragYear: Int?
    private var cachedPalette: (name: NSAppearance.Name, accent: AccentChoice, palette: TimelinePalette)?
    private var observing = false

    init(model: TimelineModel, store: CalendarStore) {
        self.model = model
        self.calendars = store
        super.init(frame: .zero)
        wantsLayer = true
        layerContentsRedrawPolicy = .onSetNeedsDisplay
        setAccessibilityRole(.slider)
        setAccessibilityLabel(String(localized: "Year overview"))
        NotificationCenter.default.addObserver(self, selector: #selector(systemColorsChanged),
                                               name: NSColor.systemColorsDidChangeNotification, object: nil)
    }

    @objc private func systemColorsChanged() {
        AccentState.shared.refreshSystem()
        cachedPalette = nil
        needsDisplay = true
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) is not used") }

    override var isFlipped: Bool { true }

    /// `.onSetNeedsDisplay` doesn't redraw on resize (window resize, the sidebar opening or closing).
    override func setFrameSize(_ newSize: NSSize) {
        let resized = newSize != frame.size
        super.setFrameSize(newSize)
        if resized { needsDisplay = true }
    }

    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        cachedPalette = nil
        needsDisplay = true
    }

    private var palette: TimelinePalette {
        let name = effectiveAppearance.name
        let accent = Theme.accentChoice
        if let cached = cachedPalette, cached.name == name, cached.accent == accent { return cached.palette }
        let resolved = TimelinePalette.resolve(for: effectiveAppearance)
        cachedPalette = (name, accent, resolved)
        return resolved
    }

    /// A change marks the band dirty; tracking re-arms when it draws (no allocation per change).
    private func observe() {
        guard !observing else { return }
        observing = true
        withObservationTracking {
            _ = model.visibleSpan
            _ = calendars.revision
            _ = model.prefs.accent
            _ = model.prefs.highlights
        } onChange: { [weak self] in
            MainActor.assumeIsolated {
                self?.observing = false
                self?.needsDisplay = true
            }
        }
    }

    // MARK: Geometry

    private func yearDays(_ year: Int) -> (first: Int, count: Int) {
        let cal = model.indexer.calendar
        let jan1 = cal.date(from: DateComponents(year: year, month: 1, day: 1)) ?? Date()
        let next = cal.date(from: DateComponents(year: year + 1, month: 1, day: 1)) ?? Date()
        let first = model.indexer.index(of: jan1)
        return (first, model.indexer.index(of: next) - first)
    }

    private var inset: CGFloat { Theme.Overview.inset }

    // MARK: Drawing

    override func draw(_ dirtyRect: NSRect) {
        guard let ctx = NSGraphicsContext.current?.cgContext else { return }
        render(in: ctx)
    }

    func render(in ctx: CGContext) {
        observe()
        let p = palette
        let w = bounds.width, h = bounds.height
        ctx.saveGState()
        defer { ctx.restoreGState() }
        ctx.textMatrix = CGAffineTransform(scaleX: 1, y: -1)
        ctx.setFillColor(p.canvas)
        ctx.fill(bounds)

        let year = dragYear ?? model.overviewYear
        let (first, n) = yearDays(year)
        refreshCache(year: year, first: first, count: n)
        let k = (w - 2 * inset) / CGFloat(n)
        let barsTop = Theme.Overview.barsTop
        let barsBottom = h - Theme.Overview.barsBottomInset
        let maxBar = barsBottom - barsTop - Theme.Overview.allDayMarkBottom

        // Highlighted days: a wash behind the bars with a solid cap, in the highlight's colour.
        if model.prefs.highlightsRevision != highlightsRevision || indexerGeneration != model.indexer.generation {
            highlightsRevision = model.prefs.highlightsRevision
            indexerGeneration = model.indexer.generation
            cacheKey = nil
            highlightIndex = HighlightIndex(model.prefs.highlights, indexer: model.indexer)
        }
        if !highlightIndex.isEmpty {
            if bandColors?.dark != p.isDark {
                var map: [HighlightColor: (mark: CGColor, wash: CGColor)] = [:]
                for color in HighlightColor.allCases {
                    let mark = Theme.highlightColor(color, dark: p.isDark).cgColor
                    map[color] = (mark, Theme.over(mark.copy(alpha: Theme.highlightBandAlpha(dark: p.isDark)) ?? mark, p.canvas))
                }
                bandColors = (p.isDark, map)
            }
            let top = barsTop, height = barsBottom - barsTop + Theme.Overview.allDayMarkBottom
            for i in 0..<n {
                guard let color = highlightIndex.tint(on: first + i), let paint = bandColors?.colors[color] else { continue }
                let x = inset + CGFloat(i) * k, width = max(k, Theme.Overview.minBarWidth)
                ctx.setFillColor(paint.wash)
                ctx.fill(CGRect(x: x, y: top, width: width, height: height))
                ctx.setFillColor(paint.mark)
                ctx.fill(CGRect(x: x, y: top, width: width, height: Theme.Overview.highlightCap))
            }
        }
        // Bars, one per day.
        for i in 0..<n where busy[i] > 0 {
            let b = min(busy[i] / Theme.Overview.busyFull, 1)
            let alpha = Theme.Overview.barMinAlpha + (Theme.Overview.barMaxAlpha - Theme.Overview.barMinAlpha) * CGFloat(b)
            let bh = max(CGFloat(b) * maxBar, Theme.Size.gridLine)
            ctx.setFillColor(p.accent.copy(alpha: alpha) ?? p.accent)
            ctx.fill(CGRect(x: inset + CGFloat(i) * k, y: barsBottom - bh,
                            width: max(k - Theme.Overview.barGap, Theme.Overview.minBarWidth), height: bh))
        }
        // All-day marks.
        for i in 0..<n {
            guard let color = allDay[i] else { continue }
            ctx.setFillColor(color)
            ctx.fill(CGRect(x: inset + CGFloat(i) * k, y: h - Theme.Overview.allDayMark - Theme.Overview.allDayMarkBottom,
                            width: max(k, Theme.Overview.minBarWidth), height: Theme.Overview.allDayMark))
        }
        // Month ticks and labels.
        let cal = model.indexer.calendar
        let font = TextStyle.smallStrong.font
        for m in 1...12 {
            guard let date = cal.date(from: DateComponents(year: year, month: m, day: 1)) else { continue }
            let x = (inset + CGFloat(model.indexer.index(of: date) - first) * k).rounded()
            ctx.setFillColor(p.separator)
            let tick = Theme.Overview.monthTickInset
            ctx.fill(CGRect(x: x, y: tick, width: Theme.Size.gridLine, height: h - 2 * tick))
            if let (line, _) = text.line(cal.shortMonthSymbols[m - 1], .smallStrong,
                                         maxWidth: k * Theme.Overview.monthLabelDays) {
                ctx.setFillColor(p.secondary)
                ctx.textPosition = CGPoint(x: x + Theme.Overview.labelInset, y: tick + font.ascender)
                CTLineDraw(line, ctx)
            }
        }
        // The visible span (in Tiles, the month).
        let span = model.visibleSpan
        let spanRect = CGRect(x: inset + CGFloat(span.start - Double(first)) * k, y: barsTop,
                              width: CGFloat(span.dayCount) * k,
                              height: barsBottom - barsTop + Theme.Overview.allDayMarkBottom)
        let half = Theme.Size.spanOutlineWidth / 2
        ctx.saveGState()
        ctx.clip(to: bounds.insetBy(dx: Theme.Size.gridLine, dy: 0))
        ctx.addPath(CGPath(roundedRect: spanRect.insetBy(dx: half, dy: half), cornerWidth: Theme.Radius.spanOutline,
                           cornerHeight: Theme.Radius.spanOutline, transform: nil))
        ctx.setStrokeColor(p.accent)
        ctx.setLineWidth(Theme.Size.spanOutlineWidth)
        ctx.strokePath()
        ctx.restoreGState()
        // Today (the accent, like today in the canvas).
        let today = model.today
        if today >= first && today < first + n {
            ctx.setFillColor(p.accent)
            ctx.fill(CGRect(x: inset + CGFloat(today - first) * k, y: barsTop, width: Theme.Overview.nowTick,
                            height: barsBottom - barsTop))
        }
        // Bottom rule.
        ctx.setFillColor(p.separator)
        ctx.fill(CGRect(x: 0, y: h - Theme.Size.gridLine, width: w, height: Theme.Size.gridLine))
    }

    private func refreshCache(year: Int, first: Int, count: Int) {
        if let key = cacheKey, key.year == year, key.revision == calendars.revision, busy.count == count { return }
        cacheKey = (year, calendars.revision)
        busy = (0..<count).map { calendars.busyHours(first + $0) }
        allDay = (0..<count).map { i in
            calendars.allDayColor(first + i).map { CGColor(srgbRed: $0.r, green: $0.g, blue: $0.b, alpha: $0.a) }
        }
    }

    // MARK: Input

    override func mouseDown(with event: NSEvent) {
        dragYear = model.overviewYear
        select(event)
    }

    override func mouseDragged(with event: NSEvent) { select(event) }

    override func mouseUp(with event: NSEvent) {
        select(event)
        dragYear = nil
        needsDisplay = true
    }

    private func select(_ event: NSEvent) {
        let p = convert(event.locationInWindow, from: nil)
        let usable = bounds.width - 2 * inset
        guard usable > 0, let year = dragYear else { return }
        model.overviewSelect(fraction: Double((p.x - inset) / usable), year: year)
    }
}

struct OverviewBandRepresentable: NSViewRepresentable {
    let model: TimelineModel
    let store: CalendarStore

    func makeNSView(context: Context) -> OverviewBand { OverviewBand(model: model, store: store) }
    func updateNSView(_ nsView: OverviewBand, context: Context) {}
}
