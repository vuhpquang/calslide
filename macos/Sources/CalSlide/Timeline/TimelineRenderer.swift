// Timeline/TimelineRenderer.swift — draws one frame of the timeline (header, all-day rows, events, open-day
// card, markers) into a CGContext from a value snapshot. Header and columns come from the same `[Column]`
// in one pass, so they can never drift. Returns where events were drawn, for clicks.
import AppKit
import CalSlideCore
import CoreText

// MARK: Frame (what to draw)

/// A calendar's colours for the canvas, made once per calendar (not per event per frame).
struct EventPaint: @unchecked Sendable {
    /// The calendar colour: stripes and stacked ticks.
    let solid: CGColor
    private let solidDark: CGColor
    private let fills: (light: CGColor, dark: CGColor)
    private let ticks: (light: CGColor, dark: CGColor)

    /// The fill is the tint composited over the canvas into one opaque colour, so an event keeps its hue on
    /// today's background and the weekend wash (a translucent fill blended with the teal wash turned muddy).
    /// `emphasis` (default 1) scales the fill, tick and stripe strength: `Theme.doneEmphasis` for a done task,
    /// translucent (see below), so it blends with whatever is under it.
    @MainActor
    init(_ color: CGColor, emphasis: CGFloat = 1) {
        self.init(light: color, dark: color, emphasis: emphasis)
    }

    /// One colour per appearance (a highlight's tokens differ between Light and Dark).
    @MainActor
    init(light: CGColor, dark: CGColor, emphasis: CGFloat = 1) {
        solid = emphasis < 1 ? (light.copy(alpha: light.alpha * emphasis) ?? light) : light
        solidDark = emphasis < 1 ? (dark.copy(alpha: dark.alpha * emphasis) ?? dark) : dark
        let canvas = Theme.canvasColors
        let lightFill = light.copy(alpha: Theme.eventFillAlpha(dark: false) * emphasis) ?? light
        let darkFill = dark.copy(alpha: Theme.eventFillAlpha(dark: true) * emphasis) ?? dark
        // A normal event's fill is composited over the canvas into one opaque colour. A dimmed one (a done
        // task) stays translucent, so it blends with the surface it actually sits on (the days-off wash, a
        // highlight's tint, today's background) instead of showing as a bright patch.
        fills = emphasis < 1 ? (lightFill, darkFill) : (Theme.over(lightFill, canvas.light), Theme.over(darkFill, canvas.dark))
        ticks = (light.copy(alpha: Theme.eventTickAlpha(dark: false) * emphasis) ?? light,
                 dark.copy(alpha: Theme.eventTickAlpha(dark: true) * emphasis) ?? dark)
    }

    func solid(dark: Bool) -> CGColor { dark ? solidDark : solid }

    /// The tinted fill of an event row/block (`Theme.eventFill`).
    func fill(dark: Bool) -> CGColor { dark ? fills.dark : fills.light }
    /// A narrow time-slot event.
    func tick(dark: Bool) -> CGColor { dark ? ticks.dark : ticks.light }
}

struct EventItem: Sendable {
    let id: String
    let title: String
    let location: String?
    /// Start time as shown ("09:30").
    let time: String
    let paint: EventPaint
    /// A completed ZenTask task: secondary title, struck through.
    var isDone = false
}

struct DayContent: Sendable {
    /// Timed events, start ascending.
    let timed: [EventItem]
    let overlaps: Set<String>
    /// Time-slot frames by event id (empty when time slots are off).
    let frames: [String: TimedFrame]
    /// Hours covered by timed events (the density bar at year zoom).
    let busyHours: Double
    /// The `minSpan` the slot frames were laid out with (as an integer key), so a cached day is rebuilt when
    /// the drawn minimum height changes (the canvas was resized, or the column went from tick to full).
    var minSpanKey = 0
}

struct DayHeader: Sendable {
    let weekdayLetter: String
    let weekdayShort: String
    let monthShort: String
    let date: String
    let dayOfMonth: Int
    /// Not one of the work days (Settings → Appearance → Working time).
    let isDayOff: Bool
    let isFirstWeekday: Bool
    let weekOfYear: Int
}

struct AllDayItem: Sendable {
    let id: String
    let title: String
    let paint: EventPaint
    let firstDay: Int
    let lastDay: Int
    let row: Int
    var isDone = false
    /// A highlight's label pill: no hit region, a leading stripe in its colour.
    var isHighlight = false
}

/// Today's highlight parts (Settings → Appearance). With all off, today is only its date in the accent.
struct TodayStyle: Equatable, Sendable {
    var border = true
    var background = true
    var badge = true
}

/// Where the last frame put the hour range, for the handles' hover, hit and drag (canvas coordinates).
struct HourArea: Equatable, Sendable {
    /// x of the gutter's leading edge (the canvas, or in Tiles the open tile).
    let minX: CGFloat
    /// y of the range's first and last hour.
    let top: CGFloat
    let bottom: CGFloat
    /// The Timeline's own gutter column: the handles line up with the hour labels' trailing edge, their hours
    /// inside the gutter. False in Tiles, where the open tile's rail starts here and the hours sit beside them.
    var isColumn = false

    /// The pointer is over the gutter: the handles show.
    func gutterContains(_ p: CGPoint) -> Bool {
        let slop = Theme.hourHandleSlop.height + Theme.Size.hourHandle.height / 2
        return p.x >= minX && p.x < minX + Theme.Size.hourGutter && p.y >= top - slop && p.y <= bottom + slop
    }

    /// The capsule of `which`, centred on its hour line.
    func handleRect(_ which: HourHandle) -> CGRect {
        let size = Theme.Size.hourHandle
        let y = which == .start ? top : bottom
        let x = isColumn ? minX + Theme.Size.hourGutter - Theme.Slots.labelInset - size.width : minX + Theme.Space.xs
        return CGRect(x: x, y: y - size.height / 2, width: size.width, height: size.height)
    }

    /// The handle under `p` (its capsule plus `Theme.hourHandleSlop`).
    func handle(at p: CGPoint) -> HourHandle? {
        let slop = Theme.hourHandleSlop
        for which in [HourHandle.start, .end]
        where handleRect(which).insetBy(dx: -slop.width, dy: -slop.height).contains(p) {
            return which
        }
        return nil
    }
}

struct TimelineFrame {
    var size: CGSize
    var columns: [Column]
    var today: Int
    /// Now within the hour range (0…1) when it is inside it.
    var nowFraction: Double?
    /// The day drawn as the open agenda card.
    var cardDay: Int?
    var timeSlots: Bool
    var weekNumbers: Bool
    var hours: ClosedRange<Int>
    var headers: [Int: DayHeader]
    var days: [Int: DayContent]
    var allDay: [AllDayItem]
    var allDayRows: Int
    /// Width of the widest start time, so titles line up after it.
    var timeWidth: CGFloat
    /// Hour guide labels in the locale's time format, by hour.
    var hourLabels: [Int: String]
    var todayStyle = TodayStyle()
    var shadeWeekends = true
    /// Minutes of the visible hours to wash on work days (outside working time); empty when off.
    var offHours: [Range<Int>] = []
    /// Set by the canvas: the pointer is in the hour gutter or a handle is being dragged (time slots on).
    var showHourHandles = false
    /// The tint colour of each visible highlighted day (the most recently made highlight wins).
    var tints: [Int: HighlightColor] = [:]
    /// The days a header drag is selecting.
    var selection: ClosedRange<Int>?
    /// Width of the hour gutter before the first column (time slots on), else 0.
    var gutter: CGFloat = 0
}

// MARK: Palette (resolved once per appearance)

struct TimelinePalette {
    let isDark: Bool
    /// `weekend` is the wash already composited over `canvas` (opaque); `todayWash` is today's background over
    /// `canvas`, `todayWashWeekend` over `weekend` (opaque too).
    let canvas, card, separator, label, secondary, tertiary, accent, onAccent, now, weekend: CGColor
    let todayWash, todayWashWeekend: CGColor
    /// Today's background on the open day's card (opaque), so opening today keeps it.
    let todayCard: CGColor
    /// The accent for small text (≥ 4.5:1 on the canvas).
    let accentText: CGColor
    /// Text of a Tiles day outside the month, drawn at full opacity over content faded to
    /// `Theme.Tiles.outsideAlpha`: ≥ 4.5:1 on every surface with any calendar's faded fill on it.
    let outsideText: CGColor
    /// The title of a done task: secondary text made readable (≥ 4.5:1) on its dimmed fill, whatever the colour.
    let doneText: CGColor
    /// Every opaque surface a day can have (canvas, days-off wash, today's background, the card, every
    /// highlight tint over each): what a translucent done-task fill can sit on.
    let surfaces: [CGColor]
    /// Highlight tints, opaque and pre-composited over each surface a day can have.
    private let tints: [TintKey: CGColor]
    /// The accent selection wash (a drag across day headers).
    let selectionWash: CGColor

    private struct TintKey: Hashable {
        let color: HighlightColor
        let base: TintBase
    }

    enum TintBase: CaseIterable { case canvas, weekend, today, todayWeekend, card, todayCard }

    /// A highlighted day's fill over `base` (opaque).
    func tint(_ color: HighlightColor, over base: TintBase) -> CGColor {
        tints[TintKey(color: color, base: base)] ?? canvas
    }

    /// The open day's card: it keeps the day's highlight tint and today's background.
    func cardFill(tint color: HighlightColor?, today: Bool) -> CGColor {
        if let color { return tint(color, over: today ? .todayCard : .card) }
        return today ? todayCard : card
    }

    /// Resolves the tokens under `appearance` (dynamic colours need the drawing appearance set).
    @MainActor
    static func resolve(for appearance: NSAppearance) -> TimelinePalette {
        var palette: TimelinePalette?
        appearance.performAsCurrentDrawingAppearance {
            let dark = Theme.isDark(appearance)
            let canvas = Theme.canvas.cgColor
            let accent = Theme.accent.cgColor
            let weekend = Theme.over(Theme.weekend.cgColor, canvas)
            let wash = accent.copy(alpha: Theme.todayWashAlpha(dark: dark)) ?? accent
            let todayWash = Theme.over(wash, canvas), todayWashWeekend = Theme.over(wash, weekend)
            let card = Theme.card.cgColor, todayCard = Theme.over(wash, card)
            // Highlight tints over every surface: text has to stay readable on all of them.
            var tints: [TintKey: CGColor] = [:]
            let bases: [(TintBase, CGColor)] = [(.canvas, canvas), (.weekend, weekend), (.today, todayWash),
                                                (.todayWeekend, todayWashWeekend), (.card, card),
                                                (.todayCard, todayCard)]
            for color in HighlightColor.allCases {
                let mark = Theme.highlightColor(color, dark: dark).cgColor
                let wash = mark.copy(alpha: Theme.highlightTintAlpha(dark: dark)) ?? mark
                for (base, under) in bases { tints[TintKey(color: color, base: base)] = Theme.over(wash, under) }
            }
            let surfaces = ([canvas, weekend, todayWash, todayWashWeekend, card, todayCard] + tints.values)
                .compactMap { NSColor(cgColor: $0) }
            let secondary = Theme.readableText(.secondaryLabelColor, on: surfaces)
            var tertiary = Theme.readableText(.tertiaryLabelColor, on: surfaces)
            if tertiary.alphaComponent > secondary.alphaComponent {
                tertiary = tertiary.withAlphaComponent(secondary.alphaComponent)  // never stronger than secondary
            }
            let outside = Theme.outsideSurfaces(surfaces, canvas: NSColor(cgColor: canvas) ?? .white, dark: dark)
            palette = TimelinePalette(
                isDark: dark,
                canvas: canvas, card: card, separator: NSColor.separatorColor.cgColor,
                label: NSColor.labelColor.cgColor, secondary: secondary.cgColor, tertiary: tertiary.cgColor,
                accent: accent,
                onAccent: Theme.onAccent.cgColor, now: Theme.now.cgColor,
                weekend: weekend, todayWash: todayWash, todayWashWeekend: todayWashWeekend,
                todayCard: todayCard,
                accentText: Theme.accentText.cgColor,
                outsideText: Theme.readableText(.tertiaryLabelColor, on: surfaces + outside).cgColor,
                doneText: Theme.readableText(.secondaryLabelColor, on: surfaces
                    + Theme.doneSurfaces(on: surfaces, dark: dark)).cgColor,
                surfaces: surfaces.map(\.cgColor),
                tints: tints,
                selectionWash: accent.copy(alpha: dark ? 0.22 : 0.14) ?? accent)
        }
        return palette!
    }
}

// MARK: Text

/// The canvas's text styles, all derived from system text styles (DESIGN.md §4).
enum TextStyle: Int, CaseIterable {
    case weekday, weekdayStrong, date, eventTitle, time, caption, captionStrong, small, smallStrong

    @MainActor static let fonts: [TextStyle: NSFont] = {
        let caption1 = NSFont.preferredFont(forTextStyle: .caption1)
        let caption2 = NSFont.preferredFont(forTextStyle: .caption2)
        let title3 = NSFont.preferredFont(forTextStyle: .title3)
        func weighted(_ f: NSFont, _ w: NSFont.Weight) -> NSFont {
            let d = f.fontDescriptor.addingAttributes([.traits: [NSFontDescriptor.TraitKey.weight: w]])
            return NSFont(descriptor: d, size: f.pointSize) ?? f
        }
        return [
            .weekday: caption1,
            .weekdayStrong: weighted(caption1, .semibold),
            .date: weighted(title3, .semibold),
            .eventTitle: weighted(caption1, .semibold),
            .time: NSFont.monospacedDigitSystemFont(ofSize: caption1.pointSize, weight: .regular),
            .caption: caption1,
            .captionStrong: weighted(caption1, .medium),
            .small: caption2,
            .smallStrong: weighted(caption2, .semibold),
        ]
    }()

    @MainActor var font: NSFont { Self.fonts[self]! }
}

/// Cached CoreText lines. Lines take their colour from the context's fill, so one line serves every
/// colour and appearance. Truncated lines are keyed by a 2 pt width bucket (the slide changes widths
/// every frame; text only changes when a bucket does).
@MainActor
final class TextCache {
    private struct Key: Hashable {
        let text: String
        let style: Int
        let width: Int  // -1 = untruncated
    }

    private struct Entry {
        let line: CTLine
        let width: CGFloat
    }

    private var lines: [Key: Entry] = [:]
    private var ellipses: [Int: CTLine] = [:]
    private static let limit = 8000

    func width(_ text: String, _ style: TextStyle) -> CGFloat { full(text, style).width }

    /// The line for `text`, truncated with an ellipsis to `maxWidth`; nil when there's no room at all.
    func line(_ text: String, _ style: TextStyle, maxWidth: CGFloat) -> (CTLine, CGFloat)? {
        guard maxWidth >= Theme.Space.s, !text.isEmpty else { return nil }
        let whole = full(text, style)
        if whole.width <= maxWidth { return (whole.line, whole.width) }
        let bucket = Int(maxWidth / 2)
        let key = Key(text: text, style: style.rawValue, width: bucket)
        if let hit = lines[key] { return (hit.line, hit.width) }
        // Too narrow for a few characters and the ellipsis: draw nothing rather than "C…".
        let prefix = String(text.prefix(Theme.Row.truncatedMinCharacters))
        guard prefix.count < text.count,
              full(prefix, style).width + full("…", style).width <= CGFloat(bucket * 2) else { return nil }
        guard let cut = CTLineCreateTruncatedLine(whole.line, Double(bucket * 2), .end, ellipsis(style)) else {
            return nil
        }
        let entry = Entry(line: cut, width: CGFloat(CTLineGetTypographicBounds(cut, nil, nil, nil)))
        store(key, entry)
        return (entry.line, entry.width)
    }

    private func full(_ text: String, _ style: TextStyle) -> Entry {
        let key = Key(text: text, style: style.rawValue, width: -1)
        if let hit = lines[key] { return hit }
        let line = Self.make(text, style)
        let entry = Entry(line: line, width: CGFloat(CTLineGetTypographicBounds(line, nil, nil, nil)))
        store(key, entry)
        return entry
    }

    private func store(_ key: Key, _ entry: Entry) {
        if lines.count >= Self.limit { lines.removeAll(keepingCapacity: true) }
        lines[key] = entry
    }

    private func ellipsis(_ style: TextStyle) -> CTLine {
        if let hit = ellipses[style.rawValue] { return hit }
        let line = Self.make("…", style)
        ellipses[style.rawValue] = line
        return line
    }

    private static func make(_ text: String, _ style: TextStyle) -> CTLine {
        let attributes: [NSAttributedString.Key: Any] = [
            .font: style.font,
            NSAttributedString.Key(kCTForegroundColorFromContextAttributeName as String): true,
        ]
        return CTLineCreateWithAttributedString(NSAttributedString(string: text, attributes: attributes))
    }
}

// MARK: Renderer

@MainActor
final class TimelineRenderer {
    let text = TextCache()
    /// Where the last frame drew the hour range (nil without time slots, or in Tiles without an open tile).
    var hourArea: HourArea?
    /// Where the last frame drew highlight pills, for their tooltips (the label can be cut off or not fit).
    var pillRegions: [(rect: CGRect, label: String)] = []
    /// Set while drawing a Tiles day outside the month (fills faded): every text uses this colour, opaque.
    var outsideText: CGColor?

    /// Draws `frame` into `ctx` (flipped: origin top-left, y down). Returns the event hit regions.
    @discardableResult
    func draw(_ frame: TimelineFrame, palette p: TimelinePalette, in ctx: CGContext) -> [HitRegion] {
        let size = frame.size
        ctx.saveGState()
        defer { ctx.restoreGState() }
        ctx.textMatrix = CGAffineTransform(scaleX: 1, y: -1)
        hourArea = nil
        pillRegions = []

        ctx.setFillColor(p.canvas)
        ctx.fill(CGRect(origin: .zero, size: size))

        let header = Theme.Size.header
        let rows = min(frame.allDayRows, Theme.Size.allDayMaxRows)
        let allDayHeight = rows > 0 ? CGFloat(rows) * Theme.Size.allDayRow + Theme.Size.contentInset : 0
        let top = header + allDayHeight
        let bottom = size.height

        // The hour gutter stays clear of the days: its share of the header's edge, then everything the columns
        // draw is clipped to the room after it (a day cut off at the leading edge ends there).
        let gutter = frame.gutter
        if gutter > 0 {
            ctx.setFillColor(p.separator)
            ctx.fill(CGRect(x: 0, y: header - Theme.Size.gridLine, width: gutter, height: Theme.Size.gridLine))
        }
        ctx.saveGState()
        if gutter > 0 { ctx.clip(to: CGRect(x: gutter, y: 0, width: size.width - gutter, height: size.height)) }

        // Weekend wash (opaque, pre-composited); none at year zoom, where it would only stripe.
        if frame.shadeWeekends {
            ctx.setFillColor(p.weekend)
            for c in frame.columns where DetailLevel.forColumnWidth(c.width) > .density
                && frame.headers[c.day]?.isDayOff == true {
                ctx.fill(CGRect(x: c.x, y: 0, width: c.width, height: size.height))
            }
        }

        // Today's background (opaque, over the weekend wash when today is a weekend day).
        let todayColumn = frame.columns.first { $0.day == frame.today }
        if frame.todayStyle.background, let c = todayColumn, DetailLevel.forColumnWidth(c.width) > .density {
            let weekend = frame.shadeWeekends && frame.headers[c.day]?.isDayOff == true
            ctx.setFillColor(weekend ? p.todayWashWeekend : p.todayWash)
            ctx.fill(CGRect(x: c.x, y: 0, width: c.width, height: size.height))
        }

        // Highlighted days: the tint over whatever the day already shows (weekend wash, today's background).
        if !frame.tints.isEmpty {
            for c in frame.columns {
                guard let color = frame.tints[c.day] else { continue }
                let dayOff = frame.shadeWeekends && frame.headers[c.day]?.isDayOff == true
                let isToday = c.day == frame.today && frame.todayStyle.background
                    && DetailLevel.forColumnWidth(c.width) > .density
                ctx.setFillColor(p.tint(color, over: Self.tintBase(dayOff: dayOff, today: isToday)))
                ctx.fill(CGRect(x: c.x, y: 0, width: c.width, height: size.height))
            }
        }

        // Off-hours wash (time slots): the hours outside working time on work days, in the days-off colour.
        // From the header's edge to the first hour and from the last hour to the bottom, so no seam shows.
        if frame.timeSlots, !frame.offHours.isEmpty {
            let lower = Double(frame.hours.lowerBound), span = Double(frame.hours.upperBound - frame.hours.lowerBound)
            let inner = bottom - top - 2 * Theme.Size.contentInset
            func washY(_ minutes: Int) -> CGFloat {
                let f = (Double(minutes) / 60 - lower) / span
                if f <= 0 { return top }
                if f >= 1 { return size.height }
                return top + Theme.Size.contentInset + inner * CGFloat(f)
            }
            for c in frame.columns {
                guard DetailLevel.forColumnWidth(c.width) > .density, let h = frame.headers[c.day], !h.isDayOff
                else { continue }
                let isToday = c.day == frame.today && frame.todayStyle.background
                if let color = frame.tints[c.day] {
                    ctx.setFillColor(p.tint(color, over: isToday ? .todayWeekend : .weekend))
                } else {
                    ctx.setFillColor(isToday ? p.todayWashWeekend : p.weekend)
                }
                for r in frame.offHours {
                    let y0 = washY(r.lowerBound), y1 = washY(r.upperBound)
                    if y1 > y0 { ctx.fill(CGRect(x: c.x, y: y0, width: c.width, height: y1 - y0)) }
                }
            }
        }

        // The open day's agenda card.
        let inset = Theme.Size.cardInset
        func cardRect(_ c: Column) -> CGRect {
            CGRect(x: c.x + inset.width, y: inset.height, width: c.width - 2 * inset.width,
                   height: size.height - 2 * inset.height)
        }
        if let cardDay = frame.cardDay, let c = frame.columns.first(where: { $0.day == cardDay }) {
            let isToday = c.day == frame.today && frame.todayStyle.background
            drawCard(cardRect(c), fill: p.cardFill(tint: frame.tints[c.day], today: isToday), p, ctx)
        }

        // Hour guides (time slots).
        let hourSpan = Double(frame.hours.upperBound - frame.hours.lowerBound)
        let guideStep = Int(hourSpan) <= Theme.Slots.shortRange ? Theme.Slots.guideHoursShort : Theme.Slots.guideHours
        func hourY(_ fraction: Double) -> CGFloat {
            top + Theme.Size.contentInset + (bottom - top - 2 * Theme.Size.contentInset) * CGFloat(fraction)
        }
        func guideY(_ hour: Int) -> CGFloat { hourY(Double(hour - frame.hours.lowerBound) / hourSpan) }
        var guideHours: [Int] = []
        if frame.timeSlots {
            for h in frame.hours where h > frame.hours.lowerBound && h < frame.hours.upperBound && h % guideStep == 0 {
                guideHours.append(h)
            }
            ctx.setStrokeColor(p.separator)
            ctx.setLineWidth(Theme.Size.gridLine)
            ctx.setLineDash(phase: 0, lengths: Theme.Slots.guideDash)
            for h in guideHours {
                let y = pixelLine(guideY(h))
                ctx.move(to: CGPoint(x: gutter, y: y))
                ctx.addLine(to: CGPoint(x: size.width, y: y))
            }
            ctx.strokePath()
            ctx.setLineDash(phase: 0, lengths: [])
        }

        // Column lines: every day down to tick width; only month starts at year zoom, or it turns to hatching.
        ctx.setStrokeColor(p.separator)
        ctx.setLineWidth(Theme.Size.gridLine)
        for c in frame.columns where DetailLevel.forColumnWidth(c.width) > .density
            || frame.headers[c.day]?.dayOfMonth == 1 {
            let x = pixelLine(c.x)
            ctx.move(to: CGPoint(x: x, y: 0))
            ctx.addLine(to: CGPoint(x: x, y: size.height))
        }
        if gutter > 0 {  // the gutter's edge, also when the first day is cut off or the columns have no lines
            ctx.move(to: CGPoint(x: pixelLine(gutter), y: 0))
            ctx.addLine(to: CGPoint(x: pixelLine(gutter), y: size.height))
        }
        ctx.strokePath()

        // Today's border, on the card's outline (it takes the card's place when today is open).
        if frame.todayStyle.border, let c = todayColumn, c.width >= Theme.Header.compactMin {
            drawTodayBorder(cardRect(c), p, ctx)
        }

        drawHeader(frame, p, ctx)
        ctx.setFillColor(p.separator)
        ctx.fill(CGRect(x: 0, y: header - Theme.Size.gridLine, width: size.width, height: Theme.Size.gridLine))

        var hits: [HitRegion] = []
        drawAllDay(frame, p, ctx, top: header, hits: &hits)

        let contentTop = top + Theme.Size.contentInset
        for c in frame.columns {
            guard let content = frame.days[c.day], !content.timed.isEmpty else { continue }
            let level = DetailLevel.forColumnWidth(c.width)
            if level == .density {
                drawDensity(content, column: c, frame, p, ctx, top: contentTop, hourY: hourY)
            } else if frame.timeSlots {
                drawSlots(content, column: c, level: level, p, ctx, hourY: hourY, hits: &hits)
            } else {
                drawStacked(content, column: c, level: level, isCard: c.day == frame.cardDay,
                            timeWidth: frame.timeWidth, p, ctx, top: contentTop, bottom: bottom - Theme.Size.contentInset, hits: &hits)
            }
        }

        drawSelection(frame, p, ctx)
        ctx.restoreGState()  // out of the columns' clip

        if frame.timeSlots {
            let area = HourArea(minX: 0, top: hourY(0), bottom: hourY(1), isColumn: true)
            hourArea = area
            drawHourLabels(guideHours, frame, area, p, ctx, guideY: guideY)
            if frame.showHourHandles {
                drawHourHandles(area, hours: frame.hours, labels: frame.hourLabels, over: p.canvas, p, ctx)
            }
            if let f = frame.nowFraction, let c = todayColumn {
                let y = hourY(f), x = max(c.x, gutter)
                ctx.setFillColor(p.now)
                ctx.fill(CGRect(x: x, y: y - Theme.Size.nowLine / 2, width: c.x + c.width - x, height: Theme.Size.nowLine))
                let r = Theme.Size.nowDot
                ctx.fillEllipse(in: CGRect(x: x + Theme.Size.gridLine - r, y: y - r, width: 2 * r, height: 2 * r))
            }
        }
        if gutter > 0 {
            // What a day cut off at the leading edge drew under the gutter can't be clicked or hovered there.
            let days = CGRect(x: gutter, y: 0, width: size.width - gutter, height: size.height)
            hits = hits.compactMap { hit in
                guard hit.rect.minX < gutter else { return hit }
                let rect = hit.rect.intersection(days)
                return rect.isEmpty ? nil : HitRegion(rect: rect, eventID: hit.eventID)
            }
            pillRegions = pillRegions.compactMap { pill in
                guard pill.rect.minX < gutter else { return pill }
                let rect = pill.rect.intersection(days)
                return rect.isEmpty ? nil : (rect, pill.label)
            }
        }
        return hits
    }

    /// Which opaque surface a tint is composited over.
    static func tintBase(dayOff: Bool, today: Bool) -> TimelinePalette.TintBase {
        switch (dayOff, today) {
        case (false, false): .canvas
        case (true, false): .weekend
        case (false, true): .today
        case (true, true): .todayWeekend
        }
    }

    /// The days a header drag is selecting: an accent wash down their columns and an outline around them.
    private func drawSelection(_ frame: TimelineFrame, _ p: TimelinePalette, _ ctx: CGContext) {
        guard let selection = frame.selection else { return }
        let columns = frame.columns.filter { selection.contains($0.day) }
        guard let first = columns.first, let last = columns.last else { return }
        ctx.setFillColor(p.selectionWash)
        for c in columns { ctx.fill(CGRect(x: c.x, y: 0, width: c.width, height: frame.size.height)) }
        let rect = CGRect(x: first.x, y: 0, width: last.x + last.width - first.x, height: frame.size.height)
        let half = Theme.Size.todayBorder / 2
        ctx.addPath(CGPath(roundedRect: rect.insetBy(dx: half, dy: half), cornerWidth: Theme.Radius.card,
                           cornerHeight: Theme.Radius.card, transform: nil))
        ctx.setStrokeColor(p.accent)
        ctx.setLineWidth(Theme.Size.todayBorder)
        ctx.strokePath()
    }

    // MARK: Header

    private func drawHeader(_ frame: TimelineFrame, _ p: TimelinePalette, _ ctx: CGContext) {
        typealias H = Theme.Header
        var lastSparse = -CGFloat.infinity
        let height = Theme.Size.header
        for c in frame.columns {
            guard let h = frame.headers[c.day] else { continue }
            let w = c.width, x = c.x
            let isToday = c.day == frame.today
            let level = DetailLevel.forColumnWidth(w)

            if level == .density {
                if h.dayOfMonth == 1 {
                    ctx.setFillColor(p.secondary)
                    ctx.fill(CGRect(x: x, y: Theme.Space.xs, width: Theme.Size.gridLine, height: height - 2 * Theme.Space.xs))
                    put(h.monthShort, .weekdayStrong, x: x + Theme.Space.xs, baseline: H.sparseBaseline,
                        maxWidth: H.monthLabelMaxWidth, p.secondary, ctx)
                }
                if isToday {
                    ctx.setFillColor(p.accent)
                    ctx.fill(CGRect(x: x, y: H.todayBarTop, width: max(w, Theme.Space.xxs), height: H.todayBar))
                }
                continue
            }
            if w < H.fullMin && w >= H.compactMin {
                put(h.weekdayLetter, .weekday, x: x + H.tightInset, baseline: H.weekdayBaseline,
                    maxWidth: w - H.tightInset, p.tertiary, ctx)
                let badged = isToday && frame.todayStyle.badge
                if badged {
                    let badge = CGRect(x: x + H.tightInset, y: H.compactBadgeTop, width: w - 2 * H.tightInset,
                                       height: H.compactBadgeHeight)
                    ctx.addPath(CGPath(roundedRect: badge, cornerWidth: Theme.Radius.compactBadge,
                                       cornerHeight: Theme.Radius.compactBadge, transform: nil))
                    ctx.setFillColor(p.accent)
                    ctx.fillPath()
                }
                let dw = text.width(h.date, .eventTitle)
                put(h.date, .eventTitle, x: x + max((w - dw) / 2, Theme.Size.gridLine), baseline: H.compactDateBaseline,
                    maxWidth: w - H.tightInset, todayDateColor(isToday, badged: badged, p, otherwise: p.label), ctx)
                if h.dayOfMonth == 1 {
                    put(h.monthShort, .smallStrong, x: x + H.tightInset, baseline: H.compactMonthBaseline,
                        maxWidth: H.weekLabelMaxWidth, p.secondary, ctx)
                }
                continue
            }
            if w < H.fullMin {
                if (h.dayOfMonth == 1 || h.isFirstWeekday) && x - lastSparse > H.sparseGap {
                    lastSparse = x
                    let label = h.dayOfMonth == 1 ? "\(h.monthShort) \(h.date)" : h.date
                    put(label, h.dayOfMonth == 1 ? .weekdayStrong : .weekday, x: x + H.tightInset,
                        baseline: H.sparseBaseline, maxWidth: H.sparseLabelMaxWidth, p.secondary, ctx)
                    if frame.weekNumbers && h.isFirstWeekday {
                        put("W\(h.weekOfYear)", .small, x: x + H.tightInset, baseline: H.sparseWeekBaseline,
                            maxWidth: H.weekLabelMaxWidth, p.tertiary, ctx)
                    }
                }
                if isToday {
                    ctx.setFillColor(p.accent)
                    ctx.fill(CGRect(x: x + Theme.Size.gridLine, y: H.todayBarTop,
                                    width: max(w - 2 * Theme.Size.gridLine, Theme.Size.gridLine), height: H.todayBar))
                }
                continue
            }

            // Weekday (or the month's name on the 1st), then the date.
            let weekday: String
            var weekdayStyle = TextStyle.weekday
            var weekdayColor = p.tertiary
            if level == .full {
                weekday = w >= H.weekdayMonthMin || h.dayOfMonth == 1 ? "\(h.weekdayShort), \(h.monthShort)" : h.weekdayShort
            } else if h.dayOfMonth == 1 {
                weekday = h.monthShort
                weekdayStyle = .weekdayStrong
                weekdayColor = p.secondary
            } else {
                weekday = w >= H.shortWeekdayMin ? h.weekdayShort : h.weekdayLetter
            }
            let textMax = w - H.textInset - Theme.Space.xxs
            // Week number on the week's first column: beside the weekday when it fits, else in its place.
            let weekLabel = frame.weekNumbers && h.isFirstWeekday ? "W\(h.weekOfYear)" : nil
            let weekWidth = weekLabel.map { text.width($0, .small) } ?? 0
            let weekdayFits = H.textInset + text.width(weekday, weekdayStyle) + 2 * Theme.Space.xs + weekWidth <= w
            if let weekLabel, !weekdayFits, h.dayOfMonth != 1 {
                put(weekLabel, .small, x: x + H.textInset, baseline: H.weekdayBaseline, maxWidth: textMax, p.tertiary, ctx)
            } else {
                put(weekday, weekdayStyle, x: x + H.textInset, baseline: H.weekdayBaseline, maxWidth: textMax,
                    weekdayColor, ctx)
                if let weekLabel, weekdayFits {
                    put(weekLabel, .small, x: x + w - weekWidth - Theme.Space.xs, baseline: H.weekdayBaseline,
                        maxWidth: weekWidth + Theme.Size.gridLine, p.tertiary, ctx)
                }
            }

            let dateWidth = text.width(h.date, .date)
            var dateX = x + H.textInset
            let badged = isToday && frame.todayStyle.badge
            if badged {
                let badge = drawTodayBadge(at: CGPoint(x: x + Theme.Space.xs, y: H.badgeTop), minSize: H.badge,
                                           dateWidth: dateWidth, maxWidth: w - Theme.Space.s, p, ctx)
                dateX = badge.midX - dateWidth / 2
            }
            put(h.date, .date, x: dateX, baseline: H.dateBaseline, maxWidth: w - Theme.Space.s,
                todayDateColor(isToday, badged: badged, p, otherwise: p.label), ctx)
        }
    }

    // MARK: All-day

    private func drawAllDay(_ frame: TimelineFrame, _ p: TimelinePalette, _ ctx: CGContext, top: CGFloat,
                            hits: inout [HitRegion]) {
        guard !frame.allDay.isEmpty else { return }
        var columnOf: [Int: Column] = [:]
        for c in frame.columns { columnOf[c.day] = c }
        for bar in frame.allDay where bar.row < Theme.Size.allDayMaxRows {
            guard let a = columnOf[bar.firstDay], let b = columnOf[bar.lastDay] else { continue }
            drawAllDayBar(bar, minX: a.x, maxX: b.x + b.width,
                          y: top + Theme.Row.allDayTop + CGFloat(bar.row) * Theme.Size.allDayRow, p, ctx, hits: &hits)
        }
    }

    // MARK: Stacked (time slots off)

    /// A day's events stacked as rows in `column` between `top` and `bottom` (Timeline columns and Tiles).
    /// What doesn't fit becomes "+N more" on its own line; where not even one row fits above that line (a
    /// squeezed tile), the day falls back to coloured ticks, so a day with events never looks empty.
    func drawStacked(_ content: DayContent, column c: Column, level wanted: DetailLevel, isCard: Bool,
                     timeWidth: CGFloat, _ p: TimelinePalette, _ ctx: CGContext,
                     top: CGFloat, bottom: CGFloat, hits: inout [HitRegion], hiddenAllDay: Int = 0) {
        typealias R = Theme.Row
        let count = content.timed.count
        let room = bottom - top
        let moreHeight = c.width >= R.textMinWidth ? Theme.Size.stackedRowTitle : 0
        func rowHeight(_ level: DetailLevel) -> CGFloat {
            switch level {
            case .full: return isCard ? Theme.Size.agendaRow : Theme.Size.stackedRow
            case .title: return Theme.Size.stackedRowTitle
            case .tick, .density: return Theme.Size.stackedTick
            }
        }
        /// Rows that fit at `level`, and whether a "+N more" line follows them. Ticks never give way to a
        /// lone "+N more": a busy day squeezed to ticks shows as many as fit.
        func fit(_ level: DetailLevel) -> (rows: Int, more: Bool) {
            let h = rowHeight(level)
            let all = max(Int((room / h).rounded(.down)), 0)
            if all >= count && hiddenAllDay == 0 { return (count, false) }
            if moreHeight > 0 && room >= moreHeight {
                let rows = max(Int(((room - moreHeight) / h).rounded(.down)), 0)
                if rows > 0 || level > .tick || count == 0 { return (min(rows, count), true) }
            }
            return (all, false)
        }
        var level = wanted
        var shown = fit(level)
        if shown.rows == 0 && level > .tick {
            level = .tick
            shown = fit(.tick)
        }
        let rowH = rowHeight(level)
        let x = c.x + R.columnInset
        let w = max(c.width - 2 * R.columnInset, Theme.Size.gridLine)
        let textX = x + Theme.Size.eventStripe + R.textInset
        var y = top
        for (i, e) in content.timed.enumerated() {
            if i == shown.rows {
                if shown.more {
                    let more = String(localized: "+\(count - i + hiddenAllDay) more")
                    let slot = CGRect(x: x, y: y, width: w, height: moreHeight)
                    put(more, .caption, x: textX, baseline: centredBaseline(slot, .caption),
                        maxWidth: w - (textX - x) - R.endInset, p.secondary, ctx)
                }
                break
            }
            if level == .tick {
                ctx.setFillColor(e.paint.solid)
                ctx.fill(CGRect(x: x, y: y, width: w, height: rowH - R.tickGap))
                y += rowH
                continue
            }
            let rect = CGRect(x: x, y: y, width: w, height: rowH - R.gap)
            fillEvent(rect, paint: e.paint, dark: p.isDark, ctx)
            let hasDot = content.overlaps.contains(e.id) && w >= R.dotMinWidth
            let textRight = x + w - (hasDot ? R.dotReserve : R.endInset)
            if level == .full {
                let titleX = textX + timeWidth + R.timeGap
                if isCard, let location = e.location {
                    let title = TextStyle.eventTitle.font
                    let line1 = rect.minY + R.agendaTop + title.ascender
                    let line2 = line1 - title.descender + TextStyle.caption.font.ascender
                    put(e.time, .time, x: textX, baseline: line1, maxWidth: timeWidth + Theme.Size.gridLine, p.secondary, ctx)
                    put(e.title, .eventTitle, x: titleX, baseline: line1, maxWidth: textRight - titleX, e.isDone ? p.doneText : p.label, ctx, strike: e.isDone)
                    put(location, .caption, x: titleX, baseline: line2, maxWidth: textRight - titleX, p.secondary, ctx)
                } else {
                    let baseline = centredBaseline(rect, .eventTitle)
                    put(e.time, .time, x: textX, baseline: baseline, maxWidth: timeWidth + Theme.Size.gridLine, p.secondary, ctx)
                    put(e.title, .eventTitle, x: titleX, baseline: baseline, maxWidth: textRight - titleX, e.isDone ? p.doneText : p.label, ctx, strike: e.isDone)
                }
            } else {
                put(e.title, .eventTitle, x: textX, baseline: centredBaseline(rect, .eventTitle),
                    maxWidth: textRight - textX, e.isDone ? p.doneText : p.label, ctx, strike: e.isDone)
            }
            if hasDot { overlapDot(CGPoint(x: x + w - R.dotInset, y: rect.midY), p, ctx) }
            hits.append(HitRegion(rect: rect, eventID: e.id))
            y += rowH
        }
        if shown.more && shown.rows >= count {
            // Every timed row fit; the all-day bars the week had no room for are counted after them.
            let slot = CGRect(x: x, y: y, width: w, height: moreHeight)
            put(String(localized: "+\(hiddenAllDay) more"), .caption, x: textX, baseline: centredBaseline(slot, .caption),
                maxWidth: w - (textX - x) - R.endInset, p.secondary, ctx)
        }
    }

    // MARK: Time slots

    /// A day's events placed by hour in `column`; `hourY` maps a fraction of the hour range to y. With
    /// `tintTicks`, ticks with room for it are tinted with a stripe (the Timeline's narrow columns); Tiles keep
    /// solid coloured ticks, its time map of short horizontal marks.
    func drawSlots(_ content: DayContent, column c: Column, level: DetailLevel, tintTicks: Bool = true,
                   _ p: TimelinePalette, _ ctx: CGContext, hourY: (Double) -> CGFloat,
                   hits: inout [HitRegion]) {
        typealias S = Theme.Slots
        typealias R = Theme.Row
        let pad: CGFloat = level == .tick ? S.tickInset : R.columnInset
        for e in content.timed {
            guard let f = content.frames[e.id] else { continue }
            let y1 = hourY(f.top), y2 = hourY(f.bottom)
            let laneWidth = (c.width - 2 * pad) / CGFloat(max(f.laneCount, 1))
            let x = c.x + pad + CGFloat(f.lane) * laneWidth
            let w = max(laneWidth - S.laneGap, Theme.Size.gridLine)
            let h = max(y2 - y1 - Theme.Size.gridLine, level == .full ? S.minBlock : S.minTick)
            let rect = CGRect(x: x, y: y1, width: w, height: h)
            if level == .tick && tintTicks && w >= S.tintedTickMinWidth && h >= S.tintedTickMinHeight {
                fillEvent(rect, paint: e.paint, dark: p.isDark, ctx)
                hits.append(HitRegion(rect: rect, eventID: e.id))
                continue
            }
            if level == .tick {
                ctx.setFillColor(e.paint.tick(dark: p.isDark))
                if w > 2 * Theme.Radius.slotTick {
                    ctx.addPath(CGPath(roundedRect: rect, cornerWidth: Theme.Radius.slotTick,
                                       cornerHeight: min(Theme.Radius.slotTick, h / 2), transform: nil))
                    ctx.fillPath()
                } else {
                    ctx.fill(rect)
                }
                if w >= Theme.Row.minHitWidth { hits.append(HitRegion(rect: rect, eventID: e.id)) }
                continue
            }
            fillEvent(rect, paint: e.paint, dark: p.isDark, ctx)
            let hasDot = content.overlaps.contains(e.id) && w >= R.dotMinWidth
            let textX = x + Theme.Size.eventStripe + R.textInset
            let maxW = x + w - (hasDot ? R.dotReserve : R.endInset) - textX
            if h >= S.titleMinHeight {
                let title = TextStyle.eventTitle.font
                let titleBaseline = min(y1 + S.topPadding + title.ascender, centredBaseline(rect, .eventTitle))
                put(e.title, .eventTitle, x: textX, baseline: titleBaseline, maxWidth: maxW, e.isDone ? p.doneText : p.label, ctx, strike: e.isDone)
                if h >= S.detailMinHeight && level == .full {
                    let detail = e.location.map { "\(e.time) · \($0)" } ?? e.time
                    let line2 = titleBaseline - title.descender + TextStyle.caption.font.ascender
                    put(detail, .caption, x: textX, baseline: line2, maxWidth: maxW, p.secondary, ctx)
                }
            }
            if hasDot && h >= 2 * R.dotInset { overlapDot(CGPoint(x: x + w - R.dotInset, y: y1 + R.dotInset), p, ctx) }
            hits.append(HitRegion(rect: rect, eventID: e.id))
        }
    }

    // MARK: Density (year zoom)

    /// One bar per day. Stacked: hanging from the top, its height by busy hours. Time slots: the busy spans
    /// at their hours, so the bar still reads as time of day. Accent-tinted, never calendar colours: at this
    /// width they would only be confetti.
    private func drawDensity(_ content: DayContent, column c: Column, _ frame: TimelineFrame, _ p: TimelinePalette,
                             _ ctx: CGContext, top: CGFloat, hourY: (Double) -> CGFloat) {
        let busy = min(content.busyHours / Theme.Overview.busyFull, 1)
        guard busy > 0 else { return }
        let alpha = Theme.Overview.barMinAlpha + (Theme.Overview.barMaxAlpha - Theme.Overview.barMinAlpha) * CGFloat(busy)
        ctx.setFillColor(p.accent.copy(alpha: alpha) ?? p.accent)
        let w = max(c.width - Theme.Overview.barGap, Theme.Overview.minBarWidth)
        if frame.timeSlots {
            for f in content.frames.values {
                let y1 = hourY(f.top)
                ctx.fill(CGRect(x: c.x, y: y1, width: w, height: max(hourY(f.bottom) - y1, Theme.Density.minHeight)))
            }
        } else {
            let h = max(CGFloat(busy) * Theme.Density.fullHeight, Theme.Density.minHeight)
            ctx.fill(CGRect(x: c.x, y: top, width: w, height: h))
        }
    }

    /// The hours in the gutter, each centred on its guide and set against the gutter's trailing edge. While the
    /// handles show, an hour too close to a handle's own gives way to it.
    private func drawHourLabels(_ hours: [Int], _ frame: TimelineFrame, _ area: HourArea, _ p: TimelinePalette,
                                _ ctx: CGContext, guideY: (Int) -> CGFloat) {
        typealias S = Theme.Slots
        let handles = frame.showHourHandles
            ? [HourHandle.start, .end].map { Self.columnHandleLabel($0, area.handleRect($0)) } : []
        for h in hours {
            guard let label = frame.hourLabels[h] else { continue }
            let line = CGRect(x: area.minX, y: guideY(h) - S.labelHeight / 2,
                              width: Theme.Size.hourGutter - S.labelInset, height: S.labelHeight)
            if handles.contains(where: { $0.minY < line.maxY && line.minY < $0.maxY }) { continue }
            putTrailing(label, .small, in: line, p.tertiary, ctx)
        }
    }

    /// Where a gutter handle's hour goes: under the first hour's handle, over the last hour's.
    private static func columnHandleLabel(_ which: HourHandle, _ handle: CGRect) -> CGRect {
        let height = Theme.Slots.labelHeight, gap = Theme.Space.xxs
        return CGRect(x: 0, y: which == .start ? handle.maxY + gap : handle.minY - gap - height,
                      width: handle.maxX, height: height)
    }

    /// One line against the trailing edge of `rect`, centred in its height (never cut: it may start before it).
    private func putTrailing(_ string: String, _ style: TextStyle, in rect: CGRect, _ color: CGColor, _ ctx: CGContext) {
        let width = text.width(string, style)
        put(string, style, x: rect.maxX - width, baseline: centredBaseline(rect, style),
            maxWidth: width + Theme.Size.gridLine, color, ctx)
    }

    // MARK: Hour handles

    /// The hour range's two handles, each with its hour: in the Timeline's gutter under or over it, in Tiles
    /// beside it on a backdrop of `surface` (the open tile's card), as it may lie over an event.
    func drawHourHandles(_ area: HourArea, hours: ClosedRange<Int>, labels: [Int: String], over surface: CGColor,
                         _ p: TimelinePalette, _ ctx: CGContext) {
        typealias S = Theme.Slots
        let backdropColor = surface.copy(alpha: S.labelBackdropAlpha) ?? surface
        for which in [HourHandle.start, .end] {
            let rect = area.handleRect(which)
            ctx.addPath(CGPath(roundedRect: rect, cornerWidth: rect.height / 2, cornerHeight: rect.height / 2,
                               transform: nil))
            ctx.setFillColor(p.accent)
            ctx.fillPath()
            let hour = which == .start ? hours.lowerBound : hours.upperBound
            guard let label = labels[hour % 24] else { continue }
            if area.isColumn {
                putTrailing(label, .smallStrong, in: Self.columnHandleLabel(which, rect), p.accentText, ctx)
                continue
            }
            let lw = text.width(label, .smallStrong)
            let backdrop = CGRect(x: rect.maxX + Theme.Space.xxs, y: rect.midY - S.labelHeight / 2,
                                  width: lw + 2 * S.labelPadding, height: S.labelHeight)
            ctx.setFillColor(backdropColor)
            ctx.addPath(CGPath(roundedRect: backdrop, cornerWidth: Theme.Radius.hourLabel,
                               cornerHeight: Theme.Radius.hourLabel, transform: nil))
            ctx.fillPath()
            put(label, .smallStrong, x: backdrop.minX + S.labelPadding, baseline: centredBaseline(backdrop, .smallStrong),
                maxWidth: lw + Theme.Size.gridLine, p.accentText, ctx)
        }
    }

    // MARK: Pieces

    /// Today's border: an accent stroke on `rect` (the card's outline), rounded like the card.
    func drawTodayBorder(_ rect: CGRect, _ p: TimelinePalette, _ ctx: CGContext) {
        let half = Theme.Size.todayBorder / 2
        let r = rect.insetBy(dx: half, dy: half)
        guard r.width > 0, r.height > 0 else { return }
        let radius = min(Theme.Radius.card, r.width / 2, r.height / 2)
        ctx.addPath(CGPath(roundedRect: r, cornerWidth: radius, cornerHeight: radius, transform: nil))
        ctx.setStrokeColor(p.accent)
        ctx.setLineWidth(Theme.Size.todayBorder)
        ctx.strokePath()
    }

    /// Today's date: on-accent over the badge, the accent (as text, ≥ 4.5:1) without it, else `otherwise`.
    func todayDateColor(_ isToday: Bool, badged: Bool, _ p: TimelinePalette, otherwise: CGColor) -> CGColor {
        guard isToday else { return otherwise }
        return badged ? p.onAccent : p.accentText
    }

    /// The open day's agenda card (Timeline column or Tiles tile): its background (`TimelinePalette.cardFill`)
    /// and a separator stroke.
    func drawCard(_ rect: CGRect, fill: CGColor, _ p: TimelinePalette, _ ctx: CGContext) {
        let path = CGPath(roundedRect: rect, cornerWidth: Theme.Radius.card, cornerHeight: Theme.Radius.card,
                          transform: nil)
        ctx.addPath(path)
        ctx.setFillColor(fill)
        ctx.fillPath()
        ctx.addPath(path)
        ctx.setStrokeColor(p.separator)
        ctx.setLineWidth(Theme.Size.gridLine)
        ctx.strokePath()
    }

    /// Today's accent badge behind a date `dateWidth` wide: at `origin`, at least `minSize`, at most `maxWidth`
    /// wide. Returns the badge, so the caller can centre the date on it.
    func drawTodayBadge(at origin: CGPoint, minSize: CGSize, dateWidth: CGFloat, maxWidth: CGFloat,
                        _ p: TimelinePalette, _ ctx: CGContext) -> CGRect {
        let badge = CGRect(x: origin.x, y: origin.y,
                           width: min(max(dateWidth + Theme.Space.s, minSize.width), maxWidth), height: minSize.height)
        ctx.addPath(CGPath(roundedRect: badge, cornerWidth: Theme.Radius.todayBadge,
                           cornerHeight: Theme.Radius.todayBadge, transform: nil))
        ctx.setFillColor(p.accent)
        ctx.fillPath()
        return badge
    }

    /// An all-day bar spanning `minX`…`maxX` (its days' edges) at `y`, titled when wide enough.
    func drawAllDayBar(_ bar: AllDayItem, minX: CGFloat, maxX: CGFloat, y: CGFloat, _ p: TimelinePalette,
                       _ ctx: CGContext, hits: inout [HitRegion]) {
        let x = minX + Theme.Space.xxs
        let w = maxX - minX - 2 * Theme.Space.xxs
        guard w >= Theme.Slots.minTick else { return }
        let rect = CGRect(x: x, y: y, width: w, height: Theme.Size.allDayBar)
        ctx.addPath(CGPath(roundedRect: rect, cornerWidth: min(Theme.Radius.allDay, w / 2),
                           cornerHeight: Theme.Radius.allDay, transform: nil))
        ctx.setFillColor(bar.paint.fill(dark: p.isDark))
        ctx.fillPath()
        var textInset = Theme.Row.allDayTextInset
        if bar.isHighlight {
            // A highlight's pill: a stripe in its colour tells it from an event.
            let stripe = CGRect(x: x, y: y, width: min(Theme.Size.eventStripe, w), height: Theme.Size.allDayBar)
            let sr = min(stripe.width / 2, stripe.height / 2)
            ctx.addPath(CGPath(roundedRect: stripe, cornerWidth: sr, cornerHeight: sr, transform: nil))
            ctx.setFillColor(bar.paint.solid(dark: p.isDark))
            ctx.fillPath()
            textInset += Theme.Size.eventStripe
        }
        if w >= Theme.Row.textMinWidth {
            put(bar.title, .captionStrong, x: x + textInset, baseline: centredBaseline(rect, .captionStrong),
                maxWidth: w - textInset - Theme.Row.allDayTextInset, bar.isDone ? p.doneText : p.label, ctx,
                strike: bar.isDone)
        }
        if bar.isHighlight {
            pillRegions.append((rect, bar.id == "highlights-more" ? String(localized: "More highlights") : bar.title))
        } else {
            hits.append(HitRegion(rect: rect, eventID: bar.id))
        }
    }

    func fillEvent(_ rect: CGRect, paint: EventPaint, dark: Bool, _ ctx: CGContext) {
        let r = min(Theme.Radius.event, rect.width / 2, rect.height / 2)
        ctx.addPath(CGPath(roundedRect: rect, cornerWidth: r, cornerHeight: r, transform: nil))
        ctx.setFillColor(paint.fill(dark: dark))
        ctx.fillPath()
        let stripe = CGRect(x: rect.minX, y: rect.minY, width: min(Theme.Size.eventStripe, rect.width), height: rect.height)
        let sr = min(stripe.width / 2, stripe.height / 2)
        ctx.addPath(CGPath(roundedRect: stripe, cornerWidth: sr, cornerHeight: sr, transform: nil))
        ctx.setFillColor(paint.solid)
        ctx.fillPath()
    }

    func overlapDot(_ centre: CGPoint, _ p: TimelinePalette, _ ctx: CGContext) {
        let r = Theme.Size.overlapDot
        ctx.setFillColor(p.now)
        ctx.fillEllipse(in: CGRect(x: centre.x - r, y: centre.y - r, width: 2 * r, height: 2 * r))
    }

    /// A 1 pt line's centre on the pixel grid.
    func pixelLine(_ v: CGFloat) -> CGFloat { v.rounded() + Theme.Size.gridLine / 2 }

    /// Baseline that centres one line of `style` vertically in `rect`.
    func centredBaseline(_ rect: CGRect, _ style: TextStyle) -> CGFloat {
        let f = style.font
        return (rect.midY + (f.ascender + f.descender) / 2).rounded()
    }

    /// Draws `string` at a baseline, truncated to `maxWidth`. Returns the drawn width.
    @discardableResult
    func put(_ string: String, _ style: TextStyle, x: CGFloat, baseline: CGFloat, maxWidth: CGFloat,
                     _ color: CGColor, _ ctx: CGContext, strike: Bool = false) -> CGFloat {
        guard let (line, width) = text.line(string, style, maxWidth: maxWidth) else { return 0 }
        defer {
            if strike {
                // A done task: a hairline through the middle of the x-height, in the text's own colour.
                ctx.setFillColor(outsideText ?? color)
                ctx.fill(CGRect(x: x, y: baseline - style.font.xHeight / 2 - Theme.Size.gridLine / 2, width: width,
                                height: Theme.Size.gridLine))
            }
        }
        if let outside = outsideText {
            // A faded day outside the month: its text stays opaque and readable.
            ctx.saveGState()
            ctx.setAlpha(1)
            ctx.setFillColor(outside)
            ctx.textPosition = CGPoint(x: x, y: baseline)
            CTLineDraw(line, ctx)
            ctx.restoreGState()
            return width
        }
        ctx.setFillColor(color)
        ctx.textPosition = CGPoint(x: x, y: baseline)
        CTLineDraw(line, ctx)
        return width
    }
}
