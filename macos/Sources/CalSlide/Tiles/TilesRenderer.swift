// Tiles/TilesRenderer.swift — draws one frame of the Tiles view (a month as weeks × 7) into a CGContext from
// a value snapshot: weekday names, the grid, each tile's date, all-day bars across the week, and the day's
// events (stacked rows, or placed by hour with time slots on). The open tile is the agenda card. It shares the
// Timeline renderer's text cache, palette and row/slot drawing, so a day looks the same in both views.
import AppKit
import CalSlideCore

/// What one Tiles frame draws.
struct TilesFrame {
    var size: CGSize
    /// Laid out by the model (slide included), row by row.
    var tiles: [Tile]
    var today: Int
    /// The tile drawn as the open agenda card.
    var cardDay: Int?
    var timeSlots: Bool
    var weekNumbers: Bool
    /// Now within the hour range (0…1) when it is inside it (time slots only).
    var nowFraction: Double?
    var headers: [Int: DayHeader]
    var days: [Int: DayContent]
    /// All-day bars per grid row (week), and how many rows each week's bars use.
    var allDay: [[AllDayItem]]
    var allDayRows: [Int]
    var timeWidth: CGFloat
    var hours: ClosedRange<Int>
}

extension TimelineRenderer {
    /// Draws `frame` into `ctx` (flipped: origin top-left, y down). Returns the event hit regions.
    @discardableResult
    func drawTiles(_ frame: TilesFrame, palette p: TimelinePalette, in ctx: CGContext) -> [HitRegion] {
        typealias T = Theme.Tiles
        let size = frame.size
        ctx.saveGState()
        defer { ctx.restoreGState() }
        ctx.textMatrix = CGAffineTransform(scaleX: 1, y: -1)

        ctx.setFillColor(p.canvas)
        ctx.fill(CGRect(origin: .zero, size: size))
        guard let first = frame.tiles.first else { return [] }

        // Weekend wash (opaque, pre-composited).
        ctx.setFillColor(p.weekend)
        for t in frame.tiles where frame.headers[t.day]?.isWeekend == true { ctx.fill(t.rect) }

        // Grid lines: between columns from the weekday strip down, and above every week.
        let row0 = frame.tiles.prefix { $0.row == first.row }
        let col0 = frame.tiles.filter { $0.col == first.col }
        ctx.setStrokeColor(p.separator)
        ctx.setLineWidth(Theme.Size.gridLine)
        for t in row0.dropFirst() {
            let x = pixelLine(t.rect.minX)
            ctx.move(to: CGPoint(x: x, y: T.weekdayHeader))
            ctx.addLine(to: CGPoint(x: x, y: size.height))
        }
        for t in col0 {
            let y = pixelLine(t.rect.minY - Theme.Size.gridLine)
            ctx.move(to: CGPoint(x: 0, y: y))
            ctx.addLine(to: CGPoint(x: size.width, y: y))
        }
        ctx.strokePath()

        // Weekday names over their columns.
        for t in row0 {
            guard let h = frame.headers[t.day] else { continue }
            let name = t.rect.width >= Theme.Header.shortWeekdayMin ? h.weekdayShort : h.weekdayLetter
            put(name, .weekday, x: t.rect.minX + T.dateInset, baseline: T.weekdayBaseline,
                maxWidth: t.rect.width - T.dateInset, p.tertiary, ctx)
        }

        // The open tile's agenda card.
        let cardTile = frame.cardDay.flatMap { day in frame.tiles.first { $0.day == day } }
        if let t = cardTile {
            let inset = Theme.Size.cardInset.width
            let path = CGPath(roundedRect: t.rect.insetBy(dx: inset, dy: inset), cornerWidth: Theme.Radius.card,
                              cornerHeight: Theme.Radius.card, transform: nil)
            ctx.addPath(path)
            ctx.setFillColor(p.card)
            ctx.fillPath()
            ctx.addPath(path)
            ctx.setStrokeColor(p.separator)
            ctx.setLineWidth(Theme.Size.gridLine)
            ctx.strokePath()
        }

        var hits: [HitRegion] = []
        // Rows of all-day bars each week keeps room for: the open tile's week shows all of them.
        func allDayRows(_ row: Int) -> Int {
            guard frame.allDayRows.indices.contains(row) else { return 0 }
            let cap = row == cardTile?.row ? Theme.Size.allDayMaxRows : T.allDayMaxRows
            return min(frame.allDayRows[row], cap)
        }
        drawTileAllDay(frame, p, ctx, maxRows: allDayRows, hits: &hits)

        for t in frame.tiles {
            guard let h = frame.headers[t.day] else { continue }
            drawTileDate(t, h, frame, p, ctx)
            guard let content = frame.days[t.day], !content.timed.isEmpty else { continue }
            let rows = allDayRows(t.row)
            let top = t.rect.minY + T.dateLine + (rows > 0 ? CGFloat(rows) * Theme.Size.allDayRow + Theme.Row.gap : 0)
            let bottom = t.rect.maxY - Theme.Size.cardInset.height
            guard bottom > top else { continue }
            if !t.inMonth { ctx.setAlpha(T.outsideAlpha) }
            let column = Column(day: t.day, x: t.rect.minX, width: t.rect.width)
            let level = DetailLevel.forColumnWidth(t.rect.width)
            if frame.timeSlots {
                let hourY = { (f: Double) -> CGFloat in top + (bottom - top) * CGFloat(f) }
                let agenda = t.day == frame.cardDay && level == .full
                if agenda {
                    drawSlotAgenda(content, tile: t, frame, p, ctx, top: top, bottom: bottom, hourY: hourY, hits: &hits)
                } else {
                    // Detail follows height here: an hour too short for a title gets coloured ticks.
                    let hourHeight = (bottom - top) / CGFloat(max(frame.hours.upperBound - frame.hours.lowerBound, 1))
                    let slotLevel = hourHeight >= Theme.Slots.titleMinHeight ? max(level, .tick) : .tick
                    drawSlots(content, column: column, level: slotLevel, p, ctx, hourY: hourY, hits: &hits)
                }
                if t.day == frame.today, let f = frame.nowFraction {
                    // Across the tile, or only the hour rail of the open tile (its labels sit beside it).
                    let width = agenda ? Theme.Size.cardInset.width + Theme.Row.columnInset + Theme.Tiles.slotRail
                        + Theme.Tiles.slotLabelGap / 2 : t.rect.width
                    let y = hourY(f)
                    ctx.setFillColor(p.now)
                    ctx.fill(CGRect(x: t.rect.minX, y: y - Theme.Size.nowLine / 2, width: width,
                                    height: Theme.Size.nowLine))
                }
            } else {
                drawStacked(content, column: column, level: max(level, .tick), isCard: t.day == frame.cardDay,
                            timeWidth: frame.timeWidth, p, ctx, top: top, bottom: bottom, hits: &hits)
            }
            if !t.inMonth { ctx.setAlpha(1) }
        }
        return hits
    }

    /// The date at the top of a tile: today on the accent badge, other months' days in tertiary, the
    /// month's name beside the 1st, and the week number on the week's first tile when asked for.
    private func drawTileDate(_ t: Tile, _ h: DayHeader, _ frame: TilesFrame, _ p: TimelinePalette, _ ctx: CGContext) {
        typealias T = Theme.Tiles
        let x = t.rect.minX, y = t.rect.minY, w = t.rect.width
        let dateWidth = text.width(h.date, .date)
        var dateX = x + T.dateInset
        var right = dateX + dateWidth
        if t.day == frame.today {
            let badge = CGRect(x: x + Theme.Space.xs, y: y + T.badgeTop,
                               width: min(max(dateWidth + Theme.Space.s, T.badge.width), w - Theme.Space.s),
                               height: T.badge.height)
            ctx.addPath(CGPath(roundedRect: badge, cornerWidth: Theme.Radius.todayBadge,
                               cornerHeight: Theme.Radius.todayBadge, transform: nil))
            ctx.setFillColor(p.accent)
            ctx.fillPath()
            dateX = badge.midX - dateWidth / 2
            right = badge.maxX
        }
        let color = t.day == frame.today ? p.onAccent : (t.inMonth ? p.label : p.tertiary)
        put(h.date, .date, x: dateX, baseline: y + T.dateBaseline, maxWidth: w - Theme.Space.s, color, ctx)
        var weekWidth: CGFloat = 0
        if frame.weekNumbers && h.isFirstWeekday {
            let label = "W\(h.weekOfYear)"
            weekWidth = text.width(label, .small)
            put(label, .small, x: x + w - weekWidth - T.dateInset, baseline: y + T.dateBaseline,
                maxWidth: weekWidth + Theme.Size.gridLine, p.tertiary, ctx)
        }
        if h.dayOfMonth == 1 {
            let monthX = right + Theme.Space.xs
            put(h.monthShort, .weekdayStrong, x: monthX, baseline: y + T.dateBaseline,
                maxWidth: x + w - weekWidth - T.dateInset - monthX, t.inMonth ? p.secondary : p.tertiary, ctx)
        }
    }

    /// The open tile with time slots on: the day's events by hour on a thin rail, each labelled beside its
    /// block (time + title), labels pushed down so they never overlap; "+N more" when they run out of room.
    private func drawSlotAgenda(_ content: DayContent, tile t: Tile, _ frame: TilesFrame, _ p: TimelinePalette,
                                _ ctx: CGContext, top: CGFloat, bottom: CGFloat, hourY: (Double) -> CGFloat,
                                hits: inout [HitRegion]) {
        typealias R = Theme.Row
        let inset = Theme.Size.cardInset.width + R.columnInset
        let railX = t.rect.minX + inset
        let labelX = railX + Theme.Tiles.slotRail + Theme.Tiles.slotLabelGap
        let labelRight = t.rect.maxX - inset
        let rowH = Theme.Size.stackedRow
        let moreHeight = Theme.Size.stackedRowTitle
        var nextLabel = top
        for (i, e) in content.timed.enumerated() {
            guard let f = content.frames[e.id] else { continue }
            let y1 = hourY(f.top)
            let block = CGRect(x: railX, y: y1, width: Theme.Tiles.slotRail,
                               height: max(hourY(f.bottom) - y1 - Theme.Size.gridLine, Theme.Slots.minTick))
            ctx.setFillColor(e.paint.solid)
            ctx.addPath(CGPath(roundedRect: block, cornerWidth: Theme.Radius.slotTick,
                               cornerHeight: min(Theme.Radius.slotTick, block.height / 2), transform: nil))
            ctx.fillPath()

            let y = max(y1, nextLabel)
            let isLast = i == content.timed.count - 1
            if y + rowH + (isLast ? 0 : moreHeight) > bottom {
                if nextLabel + moreHeight <= bottom {
                    let slot = CGRect(x: labelX, y: nextLabel, width: labelRight - labelX, height: moreHeight)
                    put(String(localized: "+\(content.timed.count - i) more"), .caption, x: labelX,
                        baseline: centredBaseline(slot, .caption), maxWidth: slot.width, p.secondary, ctx)
                }
                nextLabel = bottom
                continue  // the rail still shows every block
            }
            let label = CGRect(x: labelX - Theme.Space.xxs, y: y, width: labelRight - labelX + Theme.Space.xxs,
                               height: rowH - R.gap)
            let hasDot = content.overlaps.contains(e.id)
            let baseline = centredBaseline(label, .eventTitle)
            let titleX = labelX + frame.timeWidth + R.timeGap
            put(e.time, .time, x: labelX, baseline: baseline, maxWidth: frame.timeWidth + Theme.Size.gridLine,
                p.secondary, ctx)
            put(e.title, .eventTitle, x: titleX, baseline: baseline,
                maxWidth: labelRight - (hasDot ? R.dotReserve : R.endInset) - titleX, p.label, ctx)
            if hasDot { overlapDot(CGPoint(x: labelRight - R.dotInset, y: label.midY), p, ctx) }
            hits.append(HitRegion(rect: label, eventID: e.id))
            hits.append(HitRegion(rect: block, eventID: e.id))
            nextLabel = y + rowH
        }
    }

    /// All-day bars across each week's tiles, under the date line.
    private func drawTileAllDay(_ frame: TilesFrame, _ p: TimelinePalette, _ ctx: CGContext,
                                maxRows: (Int) -> Int, hits: inout [HitRegion]) {
        var tileOf: [Int: Tile] = [:]
        for t in frame.tiles { tileOf[t.day] = t }
        for (row, bars) in frame.allDay.enumerated() {
            let cap = maxRows(row)
            for bar in bars where bar.row < cap {
                guard let a = tileOf[bar.firstDay], let b = tileOf[bar.lastDay] else { continue }
                let x = a.rect.minX + Theme.Space.xxs
                let w = b.rect.maxX - a.rect.minX - 2 * Theme.Space.xxs
                guard w >= Theme.Slots.minTick else { continue }
                let rect = CGRect(x: x, y: a.rect.minY + Theme.Tiles.dateLine + CGFloat(bar.row) * Theme.Size.allDayRow,
                                  width: w, height: Theme.Size.allDayBar)
                let dim = !a.inMonth && !b.inMonth
                if dim { ctx.setAlpha(Theme.Tiles.outsideAlpha) }
                ctx.addPath(CGPath(roundedRect: rect, cornerWidth: min(Theme.Radius.allDay, w / 2),
                                   cornerHeight: Theme.Radius.allDay, transform: nil))
                ctx.setFillColor(bar.paint.fill(dark: p.isDark))
                ctx.fillPath()
                if w >= Theme.Row.textMinWidth {
                    put(bar.title, .captionStrong, x: x + Theme.Row.allDayTextInset,
                        baseline: centredBaseline(rect, .captionStrong),
                        maxWidth: w - 2 * Theme.Row.allDayTextInset, p.label, ctx)
                }
                if dim { ctx.setAlpha(1) }
                hits.append(HitRegion(rect: rect, eventID: bar.id))
            }
        }
    }
}
