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
    /// Hour labels by hour (time slots on), for the hour handles.
    var hourLabels: [Int: String] = [:]
    var todayStyle = TodayStyle()
    var shadeWeekends = true
    /// Minutes of the visible hours to wash on work days (outside working time); empty when off.
    var offHours: [Range<Int>] = []
    /// Set by the canvas: the pointer is in the open tile's hour gutter or a handle is being dragged.
    var showHourHandles = false
    /// The tint colour of each visible highlighted day.
    var tints: [Int: HighlightColor] = [:]
    /// The days a drag across date labels is selecting.
    var selection: ClosedRange<Int>?
}

extension TimelineRenderer {
    /// A work day's hours outside working time, washed like a day off over the tile's hour area (the open
    /// tile's agenda lists hours on its card instead, so it takes no wash).
    private func washOffHours(_ frame: TilesFrame, tile t: Tile, top: CGFloat, bottom: CGFloat,
                              _ p: TimelinePalette, _ ctx: CGContext) {
        guard !frame.offHours.isEmpty else { return }
        let lower = Double(frame.hours.lowerBound), span = Double(max(frame.hours.upperBound - frame.hours.lowerBound, 1))
        let isToday = t.day == frame.today && frame.todayStyle.background
        if let color = frame.tints[t.day] {
            ctx.setFillColor(p.tint(color, over: isToday ? .todayWeekend : .weekend))
        } else {
            ctx.setFillColor(isToday ? p.todayWashWeekend : p.weekend)
        }
        for r in frame.offHours {
            let f0 = max((Double(r.lowerBound) / 60 - lower) / span, 0)
            let f1 = min((Double(r.upperBound) / 60 - lower) / span, 1)
            guard f1 > f0 else { continue }
            let y0 = top + (bottom - top) * CGFloat(f0), y1 = top + (bottom - top) * CGFloat(f1)
            ctx.fill(CGRect(x: t.rect.minX, y: y0, width: t.rect.width, height: y1 - y0))
        }
    }

    /// Draws `frame` into `ctx` (flipped: origin top-left, y down). Returns the event hit regions.
    @discardableResult
    func drawTiles(_ frame: TilesFrame, palette p: TimelinePalette, in ctx: CGContext) -> [HitRegion] {
        typealias T = Theme.Tiles
        let size = frame.size
        ctx.saveGState()
        defer { ctx.restoreGState() }
        ctx.textMatrix = CGAffineTransform(scaleX: 1, y: -1)
        hourArea = nil
        pillRegions = []

        ctx.setFillColor(p.canvas)
        ctx.fill(CGRect(origin: .zero, size: size))
        guard let first = frame.tiles.first else { return [] }

        // Weekend wash (opaque, pre-composited).
        if frame.shadeWeekends {
            ctx.setFillColor(p.weekend)
            for t in frame.tiles where frame.headers[t.day]?.isDayOff == true { ctx.fill(t.rect) }
        }
        // Today's background (opaque, over the weekend wash when today is a weekend day).
        let todayTile = frame.tiles.first { $0.day == frame.today }
        if frame.todayStyle.background, let t = todayTile {
            let weekend = frame.shadeWeekends && frame.headers[t.day]?.isDayOff == true
            ctx.setFillColor(weekend ? p.todayWashWeekend : p.todayWash)
            ctx.fill(t.rect)
        }

        // Highlighted days: the tint over the weekend wash / today's background they already have.
        for t in frame.tiles {
            guard let color = frame.tints[t.day] else { continue }
            let dayOff = frame.shadeWeekends && frame.headers[t.day]?.isDayOff == true
            let isToday = t.day == frame.today && frame.todayStyle.background
            ctx.setFillColor(p.tint(color, over: Self.tintBase(dayOff: dayOff, today: isToday)))
            ctx.fill(t.rect)
        }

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
        func cardRect(_ t: Tile) -> CGRect { t.rect.insetBy(dx: Theme.Size.cardInset.width, dy: Theme.Size.cardInset.width) }
        var cardFill = p.card
        if let t = cardTile {
            cardFill = p.cardFill(tint: frame.tints[t.day], today: t.day == frame.today && frame.todayStyle.background)
            drawCard(cardRect(t), fill: cardFill, p, ctx)
        }
        // Today's border, on the card's outline (it takes the card's place when today is open).
        if frame.todayStyle.border, let t = todayTile { drawTodayBorder(cardRect(t), p, ctx) }

        var hits: [HitRegion] = []
        // Rows of all-day bars each week keeps room for: the open tile's week shows all of them.
        func allDayRows(_ row: Int) -> Int {
            guard frame.allDayRows.indices.contains(row) else { return 0 }
            let cap = row == cardTile?.row ? Theme.Size.allDayMaxRows : T.allDayMaxRows
            return min(frame.allDayRows[row], cap)
        }
        drawTileAllDay(frame, p, ctx, maxRows: allDayRows, hits: &hits)
        /// Where a tile's events go: under its date and all-day rows, down to the card inset. With time slots
        /// on, the open tile's hours stop `contentInset` short of its card edge, so the last hour's handle sits
        /// inside the card.
        func eventArea(_ t: Tile) -> (top: CGFloat, bottom: CGFloat) {
            let rows = allDayRows(t.row)
            let top = t.rect.minY + T.dateLine + (rows > 0 ? CGFloat(rows) * Theme.Size.allDayRow + Theme.Row.gap : 0)
            let inset = frame.timeSlots && t.day == frame.cardDay ? Theme.Size.contentInset : 0
            return (top, t.rect.maxY - Theme.Size.cardInset.height - inset)
        }

        for t in frame.tiles {
            guard let h = frame.headers[t.day] else { continue }
            drawTileDate(t, h, frame, p, ctx)
            if frame.timeSlots, !h.isDayOff, !(t.day == frame.cardDay && DetailLevel.forColumnWidth(t.rect.width) == .full) {
                let (top, bottom) = eventArea(t)
                if bottom > top {
                    if !t.inMonth { ctx.setAlpha(T.outsideAlpha) }
                    washOffHours(frame, tile: t, top: top, bottom: bottom, p, ctx)
                    if !t.inMonth { ctx.setAlpha(1) }
                }
            }
            // All-day bars this week's rows have no room for count in the tile's "+N more".
            let hiddenCap = allDayRows(t.row)
            let hidden = frame.allDay.indices.contains(t.row)
                ? frame.allDay[t.row].filter { $0.row >= hiddenCap && $0.firstDay <= t.day && t.day <= $0.lastDay }.count : 0
            guard let content = frame.days[t.day], !content.timed.isEmpty || (hidden > 0 && !frame.timeSlots) else { continue }
            let (top, bottom) = eventArea(t)
            guard bottom > top else { continue }
            if !t.inMonth {
                ctx.setAlpha(T.outsideAlpha)
                outsideText = p.outsideText
            }
            let column = Column(day: t.day, x: t.rect.minX, width: t.rect.width)
            let level = DetailLevel.forColumnWidth(t.rect.width)
            if frame.timeSlots {
                let hourY = { (f: Double) -> CGFloat in top + (bottom - top) * CGFloat(f) }
                let agenda = t.day == frame.cardDay && level == .full
                if agenda {
                    drawSlotAgenda(content, tile: t, frame, p, ctx, top: top, bottom: bottom, hourY: hourY, hits: &hits)
                    hourArea = HourArea(minX: t.rect.minX + Theme.Size.cardInset.width, top: top, bottom: bottom)
                } else {
                    // Detail follows height here: an hour too short for a title gets coloured ticks.
                    let hourHeight = (bottom - top) / CGFloat(max(frame.hours.upperBound - frame.hours.lowerBound, 1))
                    let slotLevel = hourHeight >= Theme.Slots.titleMinHeight ? max(level, .tick) : .tick
                    drawSlots(content, column: column, level: slotLevel, tintTicks: false, p, ctx, hourY: hourY,
                              hits: &hits)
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
                            timeWidth: frame.timeWidth, p, ctx, top: top, bottom: bottom, hits: &hits,
                            hiddenAllDay: hidden)
            }
            if !t.inMonth {
                ctx.setAlpha(1)
                outsideText = nil
            }
        }
        if frame.timeSlots, hourArea == nil, let t = cardTile, DetailLevel.forColumnWidth(t.rect.width) == .full {
            // An open tile without events still takes the handles.
            let (top, bottom) = eventArea(t)
            if bottom > top { hourArea = HourArea(minX: t.rect.minX + Theme.Size.cardInset.width, top: top, bottom: bottom) }
        }
        if frame.showHourHandles, let area = hourArea {
            drawHourHandles(area, hours: frame.hours, labels: frame.hourLabels, over: cardFill, p, ctx)
        }
        if let selection = frame.selection {
            let half = Theme.Size.todayBorder / 2
            for t in frame.tiles where selection.contains(t.day) {
                ctx.setFillColor(p.selectionWash)
                ctx.fill(t.rect)
                ctx.addPath(CGPath(roundedRect: t.rect.insetBy(dx: half, dy: half), cornerWidth: Theme.Radius.card,
                                   cornerHeight: Theme.Radius.card, transform: nil))
                ctx.setStrokeColor(p.accent)
                ctx.setLineWidth(Theme.Size.todayBorder)
                ctx.strokePath()
            }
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
        let isToday = t.day == frame.today
        let badged = isToday && frame.todayStyle.badge
        if badged {
            let badge = drawTodayBadge(at: CGPoint(x: x + Theme.Space.xs, y: y + T.badgeTop), minSize: T.badge,
                                       dateWidth: dateWidth, maxWidth: w - Theme.Space.s, p, ctx)
            dateX = badge.midX - dateWidth / 2
            right = badge.maxX
        }
        let color = todayDateColor(isToday, badged: badged, p, otherwise: t.inMonth ? p.label : p.tertiary)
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
                    let moreX = labelX + Theme.Size.eventStripe + Theme.Row.textInset
                    put(String(localized: "+\(content.timed.count - i) more"), .caption, x: moreX,
                        baseline: centredBaseline(slot, .caption), maxWidth: labelRight - moreX, p.secondary, ctx)
                }
                nextLabel = bottom
                continue  // the rail still shows every block
            }
            // The label is an event row (tint + stripe in the calendar colour), so it pairs with its block on
            // the rail even when it was pushed down below it.
            let label = CGRect(x: labelX, y: y, width: labelRight - labelX, height: rowH - R.gap)
            fillEvent(label, paint: e.paint, dark: p.isDark, ctx)
            let hasDot = content.overlaps.contains(e.id)
            let baseline = centredBaseline(label, .eventTitle)
            let textX = labelX + Theme.Size.eventStripe + R.textInset
            let titleX = textX + frame.timeWidth + R.timeGap
            put(e.time, .time, x: textX, baseline: baseline, maxWidth: frame.timeWidth + Theme.Size.gridLine,
                p.secondary, ctx)
            put(e.title, .eventTitle, x: titleX, baseline: baseline,
                maxWidth: labelRight - (hasDot ? R.dotReserve : R.endInset) - titleX, e.isDone ? p.doneText : p.label, ctx, strike: e.isDone)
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
                let dim = !a.inMonth && !b.inMonth
                if dim {
                    ctx.setAlpha(Theme.Tiles.outsideAlpha)
                    outsideText = p.outsideText
                }
                drawAllDayBar(bar, minX: a.rect.minX, maxX: b.rect.maxX,
                              y: a.rect.minY + Theme.Tiles.dateLine + CGFloat(bar.row) * Theme.Size.allDayRow,
                              p, ctx, hits: &hits)
                if dim {
                    ctx.setAlpha(1)
                    outsideText = nil
                }
            }
        }
    }
}
