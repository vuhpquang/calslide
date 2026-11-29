// Timeline/TimelineRenderer.swift — draws one frame of the timeline (header, all-day rows, events, open-day
// card, markers) into a CGContext from a value snapshot. Header and columns come from the same `[Column]`
// in one pass, so they can never drift. Returns where events were drawn, for clicks.
import AppKit
import CalSlideCore
import CoreText

// MARK: Frame (what to draw)

struct EventItem: Sendable {
    let id: String
    let title: String
    let location: String?
    /// Start time as shown ("09:30").
    let time: String
    let color: CGColor
}

struct DayContent: Sendable {
    /// Timed events, start ascending.
    let timed: [EventItem]
    let overlaps: Set<String>
    /// Time-slot frames by event id (empty when time slots are off).
    let frames: [String: TimedFrame]
}

struct DayHeader: Sendable {
    let weekdayLetter: String
    let weekdayShort: String
    let monthShort: String
    let date: String
    let dayOfMonth: Int
    let isWeekend: Bool
    let isFirstWeekday: Bool
    let weekOfYear: Int
}

struct AllDayItem: Sendable {
    let id: String
    let title: String
    let color: CGColor
    let firstDay: Int
    let lastDay: Int
    let row: Int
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
}

// MARK: Palette (resolved once per frame)

struct TimelinePalette {
    let isDark: Bool
    /// `weekend` is the wash already composited over `canvas` (opaque).
    let canvas, card, separator, label, secondary, tertiary, accent, onAccent, now, weekend: CGColor

    /// Resolves the tokens under `appearance` (dynamic colours need the drawing appearance set).
    @MainActor
    static func resolve(for appearance: NSAppearance) -> TimelinePalette {
        var palette: TimelinePalette?
        appearance.performAsCurrentDrawingAppearance {
            palette = TimelinePalette(
                isDark: Theme.isDark(appearance),
                canvas: Theme.canvas.cgColor, card: Theme.card.cgColor, separator: NSColor.separatorColor.cgColor,
                label: NSColor.labelColor.cgColor, secondary: NSColor.secondaryLabelColor.cgColor,
                tertiary: NSColor.tertiaryLabelColor.cgColor, accent: Theme.accent.cgColor,
                onAccent: Theme.onAccent.cgColor, now: Theme.now.cgColor,
                weekend: over(Theme.weekend.cgColor, Theme.canvas.cgColor))
        }
        return palette!
    }

    /// `top` composited over the opaque `bottom`, as one opaque colour: filling a translucent wash over
    /// full-height columns every frame costs more than everything else the canvas draws.
    private static func over(_ top: CGColor, _ bottom: CGColor) -> CGColor {
        guard let space = CGColorSpace(name: CGColorSpace.sRGB),
              let t = top.converted(to: space, intent: .defaultIntent, options: nil)?.components, t.count == 4,
              let b = bottom.converted(to: space, intent: .defaultIntent, options: nil)?.components, b.count == 4
        else { return top }
        let a = t[3]
        return CGColor(srgbRed: t[0] * a + b[0] * (1 - a), green: t[1] * a + b[1] * (1 - a),
                       blue: t[2] * a + b[2] * (1 - a), alpha: 1)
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
        guard maxWidth >= 8, !text.isEmpty else { return nil }
        let whole = full(text, style)
        if whole.width <= maxWidth { return (whole.line, whole.width) }
        let bucket = Int(maxWidth / 2)
        let key = Key(text: text, style: style.rawValue, width: bucket)
        if let hit = lines[key] { return (hit.line, hit.width) }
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

    /// Draws `frame` into `ctx` (flipped: origin top-left, y down). Returns the event hit regions.
    @discardableResult
    func draw(_ frame: TimelineFrame, palette p: TimelinePalette, in ctx: CGContext) -> [HitRegion] {
        let size = frame.size
        ctx.saveGState()
        defer { ctx.restoreGState() }
        ctx.textMatrix = CGAffineTransform(scaleX: 1, y: -1)

        ctx.setFillColor(p.canvas)
        ctx.fill(CGRect(origin: .zero, size: size))

        let header = Theme.Size.header
        let rows = min(frame.allDayRows, Theme.Size.allDayMaxRows)
        let allDayHeight = rows > 0 ? CGFloat(rows) * Theme.Size.allDayRow + Theme.Size.contentInset : 0
        let top = header + allDayHeight
        let bottom = size.height

        // Weekend wash.
        ctx.setFillColor(p.weekend)
        for c in frame.columns where c.width >= 6 && frame.headers[c.day]?.isWeekend == true {
            ctx.fill(CGRect(x: c.x, y: 0, width: c.width, height: size.height))
        }

        // The open day's agenda card.
        if let cardDay = frame.cardDay, let c = frame.columns.first(where: { $0.day == cardDay }) {
            let inset = Theme.Size.cardInset
            let rect = CGRect(x: c.x + inset.width, y: inset.height, width: c.width - 2 * inset.width,
                              height: size.height - 2 * inset.height)
            let path = CGPath(roundedRect: rect, cornerWidth: Theme.Radius.card, cornerHeight: Theme.Radius.card,
                              transform: nil)
            ctx.addPath(path)
            ctx.setFillColor(p.card)
            ctx.fillPath()
            ctx.addPath(path)
            ctx.setStrokeColor(p.separator)
            ctx.setLineWidth(Theme.Size.gridLine)
            ctx.strokePath()
        }

        // Hour guides (time slots).
        let hourSpan = Double(frame.hours.upperBound - frame.hours.lowerBound)
        let guideStep = hourSpan <= 12 ? 3 : 6
        func hourY(_ fraction: Double) -> CGFloat {
            top + Theme.Size.contentInset + (bottom - top - 2 * Theme.Size.contentInset) * CGFloat(fraction)
        }
        var guideHours: [Int] = []
        if frame.timeSlots {
            for h in frame.hours where h > frame.hours.lowerBound && h < frame.hours.upperBound && h % guideStep == 0 {
                guideHours.append(h)
            }
            ctx.setStrokeColor(p.separator)
            ctx.setLineWidth(Theme.Size.gridLine)
            ctx.setLineDash(phase: 0, lengths: [2, 4])
            for h in guideHours {
                let y = (hourY(Double(h - frame.hours.lowerBound) / hourSpan)).rounded() + 0.5
                ctx.move(to: CGPoint(x: 0, y: y))
                ctx.addLine(to: CGPoint(x: size.width, y: y))
            }
            ctx.strokePath()
            ctx.setLineDash(phase: 0, lengths: [])
        }

        // Column lines.
        ctx.setStrokeColor(p.separator)
        ctx.setLineWidth(Theme.Size.gridLine)
        // Every day at tick width and up; only month starts at year (density) width, or it turns to hatching.
        for c in frame.columns where c.width >= 6 || frame.headers[c.day]?.dayOfMonth == 1 {
            let x = c.x.rounded() + 0.5
            ctx.move(to: CGPoint(x: x, y: 0))
            ctx.addLine(to: CGPoint(x: x, y: size.height))
        }
        ctx.strokePath()

        drawHeader(frame, p, ctx)
        ctx.setFillColor(p.separator)
        ctx.fill(CGRect(x: 0, y: header - Theme.Size.gridLine, width: size.width, height: Theme.Size.gridLine))

        var hits: [HitRegion] = []
        drawAllDay(frame, p, ctx, top: header, hits: &hits)

        for c in frame.columns {
            guard let content = frame.days[c.day], !content.timed.isEmpty else { continue }
            let level = DetailLevel.forColumnWidth(c.width)
            if frame.timeSlots {
                drawSlots(content, column: c, level: level, frame, p, ctx, hourY: hourY, hits: &hits)
            } else {
                drawStacked(content, column: c, level: level, isCard: c.day == frame.cardDay, frame, p, ctx,
                            top: top + Theme.Size.contentInset, bottom: bottom - Theme.Size.contentInset,
                            hits: &hits)
            }
        }

        if frame.timeSlots {
            drawHourLabels(guideHours, frame, p, ctx, hourY: hourY)
            if let f = frame.nowFraction, let c = frame.columns.first(where: { $0.day == frame.today }) {
                let y = hourY(f)
                ctx.setFillColor(p.now)
                ctx.fill(CGRect(x: c.x, y: y - Theme.Size.nowLine / 2, width: c.width, height: Theme.Size.nowLine))
                let r = Theme.Size.nowDot
                ctx.fillEllipse(in: CGRect(x: c.x + 1 - r, y: y - r, width: 2 * r, height: 2 * r))
            }
        }
        return hits
    }

    // MARK: Header

    private func drawHeader(_ frame: TimelineFrame, _ p: TimelinePalette, _ ctx: CGContext) {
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
                    put(h.monthShort, .weekdayStrong, x: x + Theme.Space.xs, baseline: Theme.Header.sparseBaseline, maxWidth: 60, p.secondary, ctx)
                }
                if isToday {
                    ctx.setFillColor(p.accent)
                    ctx.fill(CGRect(x: x, y: Theme.Header.todayBarTop, width: max(w, 2), height: Theme.Size.todayBar))
                }
                continue
            }
            if w < Theme.Size.headerFullMin && w >= Theme.Size.headerCompactMin {
                put(h.weekdayLetter, .weekday, x: x + 3, baseline: Theme.Header.weekdayBaseline, maxWidth: w - 3, p.tertiary, ctx)
                if isToday {
                    let badge = CGRect(x: x + Theme.Space.xxs, y: Theme.Header.compactBadgeTop, width: w - 2 * Theme.Space.xxs,
                                       height: Theme.Header.compactBadgeHeight)
                    ctx.addPath(CGPath(roundedRect: badge, cornerWidth: Theme.Radius.compactBadge,
                                       cornerHeight: Theme.Radius.compactBadge, transform: nil))
                    ctx.setFillColor(p.accent)
                    ctx.fillPath()
                }
                let dw = text.width(h.date, .eventTitle)
                put(h.date, .eventTitle, x: x + max((w - dw) / 2, 1), baseline: Theme.Header.compactDateBaseline, maxWidth: w - 2,
                    isToday ? p.onAccent : p.label, ctx)
                if h.dayOfMonth == 1 {
                    put(h.monthShort, .smallStrong, x: x + 3, baseline: Theme.Header.compactMonthBaseline, maxWidth: 40, p.secondary, ctx)
                }
                continue
            }
            if w < Theme.Size.headerFullMin {
                if (h.dayOfMonth == 1 || h.isFirstWeekday) && x - lastSparse > Theme.Size.sparseLabelGap {
                    lastSparse = x
                    let label = h.dayOfMonth == 1 ? "\(h.monthShort) \(h.date)" : h.date
                    put(label, h.dayOfMonth == 1 ? .weekdayStrong : .weekday, x: x + Theme.Space.xxs, baseline: Theme.Header.sparseBaseline,
                        maxWidth: 80, p.secondary, ctx)
                    if frame.weekNumbers && h.isFirstWeekday {
                        put("W\(h.weekOfYear)", .small, x: x + Theme.Space.xxs, baseline: Theme.Header.sparseWeekBaseline, maxWidth: 40, p.tertiary, ctx)
                    }
                }
                if isToday {
                    ctx.setFillColor(p.accent)
                    ctx.fill(CGRect(x: x + 1, y: Theme.Header.todayBarTop, width: max(w - 2, 1), height: Theme.Size.todayBar))
                }
                continue
            }

            // Weekday (or the month's name on the 1st), then the date.
            let wide = w >= 120
            let weekday: String
            var weekdayStyle = TextStyle.weekday
            var weekdayColor = p.tertiary
            if wide {
                weekday = w > 170 || h.dayOfMonth == 1 ? "\(h.weekdayShort), \(h.monthShort)" : h.weekdayShort
            } else if h.dayOfMonth == 1 {
                weekday = h.monthShort
                weekdayStyle = .weekdayStrong
                weekdayColor = p.secondary
            } else {
                weekday = w >= 44 ? h.weekdayShort : h.weekdayLetter
            }
            // Week number on the week's first column: beside the weekday when it fits, else in its place.
            let weekLabel = frame.weekNumbers && h.isFirstWeekday ? "W\(h.weekOfYear)" : nil
            let weekWidth = weekLabel.map { text.width($0, .small) } ?? 0
            let weekdayFits = 6 + text.width(weekday, weekdayStyle) + Theme.Space.xs + weekWidth + Theme.Space.xs <= w
            if let weekLabel, !weekdayFits, h.dayOfMonth != 1 {
                put(weekLabel, .small, x: x + 6, baseline: Theme.Header.weekdayBaseline, maxWidth: w - 8, p.tertiary, ctx)
            } else {
                put(weekday, weekdayStyle, x: x + 6, baseline: Theme.Header.weekdayBaseline, maxWidth: w - 8, weekdayColor, ctx)
                if let weekLabel, weekdayFits {
                    put(weekLabel, .small, x: x + w - weekWidth - Theme.Space.xs, baseline: Theme.Header.weekdayBaseline,
                        maxWidth: weekWidth + 1, p.tertiary, ctx)
                }
            }

            let dateWidth = text.width(h.date, .date)
            var dateX = x + Theme.Space.s
            if isToday {
                let badge = CGRect(x: x + Theme.Space.xs, y: Theme.Header.badgeTop,
                                   width: min(max(dateWidth + Theme.Space.s, Theme.Size.todayBadge.width), w - Theme.Space.s),
                                   height: Theme.Size.todayBadge.height)
                ctx.addPath(CGPath(roundedRect: badge, cornerWidth: Theme.Radius.todayBadge,
                                   cornerHeight: Theme.Radius.todayBadge, transform: nil))
                ctx.setFillColor(p.accent)
                ctx.fillPath()
                dateX = badge.midX - dateWidth / 2
            }
            put(h.date, .date, x: dateX, baseline: Theme.Header.dateBaseline, maxWidth: w - Theme.Space.s, isToday ? p.onAccent : p.label, ctx)
        }
    }

    // MARK: All-day

    private func drawAllDay(_ frame: TimelineFrame, _ p: TimelinePalette, _ ctx: CGContext, top: CGFloat,
                            hits: inout [HitRegion]) {
        guard !frame.allDay.isEmpty else { return }
        var columnOf: [Int: Column] = [:]
        for c in frame.columns { columnOf[c.day] = c }
        let fillAlpha = Theme.eventFillAlpha(dark: p.isDark)
        for bar in frame.allDay where bar.row < Theme.Size.allDayMaxRows {
            guard let a = columnOf[bar.firstDay], let b = columnOf[bar.lastDay] else { continue }
            let x = a.x + Theme.Space.xxs
            let w = b.x + b.width - a.x - 2 * Theme.Space.xxs
            guard w >= 3 else { continue }
            let rect = CGRect(x: x, y: top + 3 + CGFloat(bar.row) * Theme.Size.allDayRow, width: w,
                              height: Theme.Size.allDayBar)
            ctx.addPath(CGPath(roundedRect: rect, cornerWidth: min(Theme.Radius.allDay, w / 2),
                               cornerHeight: Theme.Radius.allDay, transform: nil))
            ctx.setFillColor(bar.color.copy(alpha: fillAlpha) ?? bar.color)
            ctx.fillPath()
            if w > 30 {
                put(bar.title, .captionStrong, x: x + 5, baseline: centredBaseline(rect, .captionStrong),
                    maxWidth: w - 8, p.label, ctx)
            }
            hits.append(HitRegion(rect: rect, eventID: bar.id))
        }
    }

    // MARK: Stacked (time slots off)

    private func drawStacked(_ content: DayContent, column c: Column, level: DetailLevel, isCard: Bool,
                             _ frame: TimelineFrame, _ p: TimelinePalette, _ ctx: CGContext,
                             top: CGFloat, bottom: CGFloat, hits: inout [HitRegion]) {
        let rowH: CGFloat
        switch level {
        case .full: rowH = isCard ? Theme.Size.agendaRow : Theme.Size.stackedRow
        case .title: rowH = Theme.Size.stackedRowTitle
        case .tick, .density: rowH = Theme.Size.stackedTick
        }
        let inset = level == .density ? 0 : Theme.Size.eventInset
        let x = c.x + inset
        let w = max(c.width - 2 * inset, 1)
        let fillAlpha = Theme.eventFillAlpha(dark: p.isDark)
        var y = top
        for (i, e) in content.timed.enumerated() {
            if y + rowH > bottom {
                if level >= .title || c.width >= 30 {
                    let more = String(localized: "+\(content.timed.count - i) more")
                    put(more, .caption, x: x + 5, baseline: y + 11, maxWidth: w - 8, p.secondary, ctx)
                }
                break
            }
            if level <= .tick {
                ctx.setFillColor(e.color)
                ctx.fill(CGRect(x: x, y: y, width: w, height: rowH - 1))
                y += rowH
                continue
            }
            let rect = CGRect(x: x, y: y, width: w, height: rowH - 2)
            fillEvent(rect, color: e.color, alpha: fillAlpha, ctx)
            let hasDot = content.overlaps.contains(e.id) && w > 14
            let textX = x + Theme.Size.eventStripe + 5
            let textRight = x + w - (hasDot ? 12 : 4)
            if level == .full {
                let titleX = textX + frame.timeWidth + 6
                if isCard, let location = e.location {
                    let line1 = rect.minY + 13
                    put(e.time, .time, x: textX, baseline: line1, maxWidth: frame.timeWidth + 1, p.secondary, ctx)
                    put(e.title, .eventTitle, x: titleX, baseline: line1, maxWidth: textRight - titleX, p.label, ctx)
                    put(location, .caption, x: titleX, baseline: line1 + 14, maxWidth: textRight - titleX,
                        p.secondary, ctx)
                } else {
                    let baseline = centredBaseline(rect, .eventTitle)
                    put(e.time, .time, x: textX, baseline: baseline, maxWidth: frame.timeWidth + 1, p.secondary, ctx)
                    put(e.title, .eventTitle, x: titleX, baseline: baseline, maxWidth: textRight - titleX, p.label, ctx)
                }
            } else {
                put(e.title, .eventTitle, x: textX, baseline: centredBaseline(rect, .eventTitle),
                    maxWidth: textRight - textX, p.label, ctx)
            }
            if hasDot { overlapDot(CGPoint(x: x + w - 6, y: rect.midY), p, ctx) }
            hits.append(HitRegion(rect: rect, eventID: e.id))
            y += rowH
        }
    }

    // MARK: Time slots

    private func drawSlots(_ content: DayContent, column c: Column, level: DetailLevel, _ frame: TimelineFrame,
                           _ p: TimelinePalette, _ ctx: CGContext, hourY: (Double) -> CGFloat,
                           hits: inout [HitRegion]) {
        let pad: CGFloat = level == .density ? 0 : (level == .tick ? 1 : Theme.Size.eventInset)
        let gap: CGFloat = level == .density ? 0 : 1.5
        let fillAlpha = Theme.eventFillAlpha(dark: p.isDark)
        let tickAlpha = Theme.eventTickAlpha(dark: p.isDark)
        for e in content.timed {
            guard let f = content.frames[e.id] else { continue }
            let y1 = hourY(f.top), y2 = hourY(f.bottom)
            let laneWidth = (c.width - 2 * pad) / CGFloat(max(f.laneCount, 1))
            let x = c.x + pad + CGFloat(f.lane) * laneWidth
            let w = max(laneWidth - gap, 1)
            let h = max(y2 - y1 - (level == .density ? 0 : 1), level == .full ? 14 : 2)
            let rect = CGRect(x: x, y: y1, width: w, height: h)
            if level <= .tick {
                ctx.setFillColor(e.color.copy(alpha: tickAlpha) ?? e.color)
                if level == .tick && w > 4 {
                    ctx.addPath(CGPath(roundedRect: rect, cornerWidth: Theme.Radius.slotTick,
                                       cornerHeight: min(Theme.Radius.slotTick, h / 2), transform: nil))
                    ctx.fillPath()
                } else {
                    ctx.fill(rect)
                }
                if w >= 6 { hits.append(HitRegion(rect: rect, eventID: e.id)) }
                continue
            }
            fillEvent(rect, color: e.color, alpha: fillAlpha, ctx)
            let hasDot = content.overlaps.contains(e.id) && w > 14
            let textX = x + Theme.Size.eventStripe + 4
            let maxW = w - Theme.Size.eventStripe - (hasDot ? 14 : 6)
            if h >= 13 {
                let titleBaseline = y1 + min(12, centredBaseline(rect, .eventTitle) - y1)
                put(e.title, .eventTitle, x: textX, baseline: titleBaseline, maxWidth: maxW, p.label, ctx)
                if h >= 28 && level == .full {
                    let detail = e.location.map { "\(e.time) · \($0)" } ?? e.time
                    put(detail, .caption, x: textX, baseline: titleBaseline + 13, maxWidth: maxW, p.secondary, ctx)
                }
            }
            if hasDot { overlapDot(CGPoint(x: x + w - 5, y: y1 + 5), p, ctx) }
            hits.append(HitRegion(rect: rect, eventID: e.id))
        }
    }

    private func drawHourLabels(_ hours: [Int], _ frame: TimelineFrame, _ p: TimelinePalette, _ ctx: CGContext,
                                hourY: (Double) -> CGFloat) {
        let span = Double(frame.hours.upperBound - frame.hours.lowerBound)
        for h in hours {
            let label = String(format: "%02d:00", h)
            let lw = text.width(label, .small)
            let y = hourY(Double(h - frame.hours.lowerBound) / span)
            let backdrop = CGRect(x: Theme.Space.xxs, y: y - 13, width: lw + 6, height: 12)
            ctx.setFillColor(p.canvas.copy(alpha: Theme.hourLabelBackdropAlpha) ?? p.canvas)
            ctx.addPath(CGPath(roundedRect: backdrop, cornerWidth: Theme.Radius.hourLabel, cornerHeight: Theme.Radius.hourLabel,
                               transform: nil))
            ctx.fillPath()
            put(label, .small, x: Theme.Space.xxs + 3, baseline: y - 4, maxWidth: lw + 1, p.tertiary, ctx)
        }
    }

    // MARK: Pieces

    private func fillEvent(_ rect: CGRect, color: CGColor, alpha: CGFloat, _ ctx: CGContext) {
        let r = min(Theme.Radius.event, rect.width / 2, rect.height / 2)
        ctx.addPath(CGPath(roundedRect: rect, cornerWidth: r, cornerHeight: r, transform: nil))
        ctx.setFillColor(color.copy(alpha: alpha) ?? color)
        ctx.fillPath()
        let stripe = CGRect(x: rect.minX, y: rect.minY, width: min(Theme.Size.eventStripe, rect.width), height: rect.height)
        let sr = min(stripe.width / 2, stripe.height / 2)
        ctx.addPath(CGPath(roundedRect: stripe, cornerWidth: sr, cornerHeight: sr, transform: nil))
        ctx.setFillColor(color)
        ctx.fillPath()
    }

    private func overlapDot(_ centre: CGPoint, _ p: TimelinePalette, _ ctx: CGContext) {
        let r = Theme.Size.overlapDot
        ctx.setFillColor(p.now)
        ctx.fillEllipse(in: CGRect(x: centre.x - r, y: centre.y - r, width: 2 * r, height: 2 * r))
    }

    /// Baseline that centres one line of `style` vertically in `rect`.
    private func centredBaseline(_ rect: CGRect, _ style: TextStyle) -> CGFloat {
        let f = style.font
        return (rect.midY + (f.ascender + f.descender) / 2).rounded()
    }

    /// Draws `string` at a baseline, truncated to `maxWidth`. Returns the drawn width.
    @discardableResult
    private func put(_ string: String, _ style: TextStyle, x: CGFloat, baseline: CGFloat, maxWidth: CGFloat,
                     _ color: CGColor, _ ctx: CGContext) -> CGFloat {
        guard let (line, width) = text.line(string, style, maxWidth: maxWidth) else { return 0 }
        ctx.setFillColor(color)
        ctx.textPosition = CGPoint(x: x, y: baseline)
        CTLineDraw(line, ctx)
        return width
    }
}
