// Timeline/TimelineData.swift — builds the renderer's `TimelineFrame` (and Tiles' `TilesFrame`) from the
// model, the store and the prefs. Everything that doesn't change while the pointer slides (bucketed events,
// overlaps, time-slot frames, header strings, all-day rows) is cached per store revision, so a frame only lays out columns.
import AppKit
import CalSlideCore

@MainActor
final class TimelineData {
    private let model: TimelineModel
    private let calendars: CalendarStore
    private let prefs: Prefs
    private var indexer: DayIndexer { model.indexer }

    private var revision = -1
    private var hours = 0...24
    private var hidden: Set<String> = []
    private var timeFormat: TimeFormat
    /// The first day of the week the headers (week starts, week numbers) were made with.
    private var firstWeekday: Int
    /// The work days the headers' day-off flags were made with.
    private var workDays: Set<Int>
    /// The indexer's calendar with that first day of the week, for week numbers.
    private var weekCalendar: Calendar
    private var contents: [Int: DayContent] = [:]
    private var slotContents: [Int: DayContent] = [:]
    private var headers: [Int: DayHeader] = [:]
    private var paints: [String: EventPaint] = [:]
    /// The same calendars' dimmed paints, for done tasks.
    private var donePaints: [String: EventPaint] = [:]
    private var hourLabels: [Int: String] = [:]
    private var allDayKey: ClosedRange<Int>?
    private var allDayCache: (bars: [AllDayItem], rows: Int) = ([], 0)
    /// Tiles: all-day rows per week, by the week's first day.
    private var weekAllDay: [Int: (bars: [AllDayItem], rows: Int)] = [:]
    private var timeFormatter: DateFormatter
    private(set) var timeWidth: CGFloat = 0
    /// The user's highlights as last read, and the day lookup built from them (rebuilt only when they change).
    private var highlightList: [Highlight] = []
    private var highlightsRevision = -1
    /// The `DayIndexer.generation` the caches were made under.
    private var indexerGeneration = 0
    private var highlightIndex = HighlightIndex.empty
    /// Highlight pills' paints by colour (built once per store revision, like the calendars').
    private var highlightPaints: [HighlightColor: EventPaint] = [:]

    init(model: TimelineModel, store: CalendarStore, prefs: Prefs) {
        self.model = model
        self.calendars = store
        self.prefs = prefs
        timeFormat = prefs.timeFormat
        timeFormatter = prefs.timeFormat.formatter(calendar: model.indexer.calendar)
        firstWeekday = model.firstWeekday
        workDays = prefs.workDays
        weekCalendar = Self.weekCalendar(base: model.indexer.calendar, firstWeekday: model.firstWeekday)
    }

    /// The calendar week numbers come from: `base` starting on `firstWeekday`. Weeks starting on Monday are
    /// ISO 8601 weeks (the first week has at least 4 days); other first days keep `base`'s rule.
    static func weekCalendar(base: Calendar, firstWeekday: Int) -> Calendar {
        var cal = base
        cal.firstWeekday = firstWeekday
        if firstWeekday == 2 { cal.minimumDaysInFirstWeek = 4 }
        return cal
    }

    /// The frame for the current state at `size`.
    func frame(size: CGSize, text: TextCache) -> TimelineFrame {
        refreshIfNeeded()
        measureTimeWidth(text)
        let columns = model.columns(width: Double(size.width))
        let slots = prefs.timeSlots
        var days: [Int: DayContent] = [:]
        var headerMap: [Int: DayHeader] = [:]
        days.reserveCapacity(columns.count)
        headerMap.reserveCapacity(columns.count)
        let visible = (columns.first?.day ?? 0)...(columns.last?.day ?? 0)
        let allDay = allDayBars(visible)
        // The hour area's height, as the renderer computes it: below the header and the all-day rows.
        let allDayHeight = allDay.rows > 0
            ? CGFloat(min(allDay.rows, Theme.Size.allDayMaxRows)) * Theme.Size.allDayRow + Theme.Size.contentInset : 0
        let hourHeight = size.height - Theme.Size.header - allDayHeight - 2 * Theme.Size.contentInset
        for c in columns {
            let level = DetailLevel.forColumnWidth(c.width)
            days[c.day] = content(c.day, slots: slots, minSpan: slots ? Self.minSpan(level: level, height: hourHeight) : 0)
            headerMap[c.day] = header(c.day)
        }
        let today = model.today
        var tints: [Int: HighlightColor] = [:]
        if !highlightIndex.isEmpty {
            for c in columns { if let t = highlightIndex.tint(on: c.day) { tints[c.day] = t } }
        }
        var frame = TimelineFrame(size: size, columns: columns, today: today, nowFraction: slots ? nowFraction(today) : nil,
                             cardDay: model.cardDay, timeSlots: slots, weekNumbers: prefs.weekNumbers, hours: hours,
                             headers: headerMap, days: days, allDay: allDay.bars, allDayRows: allDay.rows,
                             timeWidth: timeWidth, hourLabels: slots ? hourLabelStrings() : [:],
                             todayStyle: todayStyle, shadeWeekends: prefs.shadeWeekends,
                             offHours: offHours(slots: slots))
        frame.tints = tints
        frame.selection = model.selection
        frame.gutter = CGFloat(model.gutter)
        return frame
    }

    /// The highlights covering `day`, in creation order.
    func highlights(on day: Int) -> [Highlight] {
        refreshIfNeeded()
        return highlightIndex.highlights(on: day)
    }

    /// Tiles: the frame for the current state at `size` (the month grid under its weekday names).
    func tilesFrame(size: CGSize, text: TextCache) -> TilesFrame {
        refreshIfNeeded()
        measureTimeWidth(text)
        let tiles = model.tiles(size: size)
        let slots = prefs.timeSlots
        var days: [Int: DayContent] = [:]
        var headerMap: [Int: DayHeader] = [:]
        days.reserveCapacity(tiles.count)
        headerMap.reserveCapacity(tiles.count)
        let weeks = model.monthGrid.weeks
        let allDay = weeks.map { week in weekAllDayBars(week[0]...week[week.count - 1]) }
        let cardRow = model.cardDay.flatMap { day in tiles.first { $0.day == day }?.row }
        for t in tiles {
            var span = 0.0
            if slots {
                // The tile's hour area as `drawTiles` computes it (`eventArea`): under the date and the all-day
                // rows, down to the card inset; the open tile keeps `contentInset` at the bottom.
                typealias T = Theme.Tiles
                let rows = allDay.indices.contains(t.row)
                    ? min(allDay[t.row].rows, t.row == cardRow ? Theme.Size.allDayMaxRows : T.allDayMaxRows) : 0
                let isCard = t.day == model.cardDay
                let top = T.dateLine + (rows > 0 ? CGFloat(rows) * Theme.Size.allDayRow + Theme.Row.gap : 0)
                let height = t.rect.height - top - Theme.Size.cardInset.height - (isCard ? Theme.Size.contentInset : 0)
                let level = DetailLevel.forColumnWidth(t.rect.width)
                let hourHeight = height / CGFloat(max(hours.upperBound - hours.lowerBound, 1))
                // `.full` blocks (min 16 pt) only where `drawTiles` draws them: not in the open tile's agenda
                // (a thin rail there) and only where an hour is tall enough for a title.
                let drawn: DetailLevel = (isCard && level == .full) || hourHeight < Theme.Slots.titleMinHeight
                    ? .tick : max(level, .tick)
                span = Self.minSpan(level: drawn, height: height)
            }
            days[t.day] = content(t.day, slots: slots, minSpan: span)
            headerMap[t.day] = header(t.day)
        }
        let today = model.today
        var tints: [Int: HighlightColor] = [:]
        if !highlightIndex.isEmpty {
            for t in tiles { if let c = highlightIndex.tint(on: t.day) { tints[t.day] = c } }
        }
        var frame = TilesFrame(size: size, tiles: tiles, today: today, cardDay: model.cardDay, timeSlots: slots,
                          weekNumbers: prefs.weekNumbers, nowFraction: slots ? nowFraction(today) : nil,
                          headers: headerMap, days: days, allDay: allDay.map(\.bars), allDayRows: allDay.map(\.rows),
                          timeWidth: timeWidth, hours: hours, hourLabels: slots ? hourLabelStrings() : [:],
                          todayStyle: todayStyle, shadeWeekends: prefs.shadeWeekends,
                          offHours: offHours(slots: slots))
        frame.tints = tints
        frame.selection = model.selection
        return frame
    }

    /// The minutes of the visible hours that are outside working time, to wash on work days; none unless
    /// time slots are on and "Shade hours outside working time" is.
    private func offHours(slots: Bool) -> [Range<Int>] {
        guard slots, prefs.shadeOffHours else { return [] }
        return prefs.workingTime.offHourRanges(visible: HourRange(start: hours.lowerBound, end: hours.upperBound))
    }

    /// Today's highlight parts (Settings → Appearance).
    private var todayStyle: TodayStyle {
        TodayStyle(border: prefs.todayBorder, background: prefs.todayBackground, badge: prefs.todayBadge)
    }

    /// A calendar's paint (grey when the calendar is unknown).
    func paint(_ calendarID: String, done: Bool = false) -> EventPaint {
        refreshIfNeeded()
        if done {
            if let hit = donePaints[calendarID] { return hit }
            let base = paint(calendarID)
            let dimmed = EventPaint(base.solid, emphasis: Theme.doneEmphasis)
            donePaints[calendarID] = dimmed
            return dimmed
        }
        if let hit = paints[calendarID] { return hit }
        let grey = EventPaint(NSColor.systemGray.cgColor)
        paints[calendarID] = grey
        return grey
    }

    /// "06:00" / "6 AM": hour labels in the clock event times use. With AM/PM the minutes go: "10:00 AM" doesn't
    /// fit the hour gutter.
    private func hourLabelStrings() -> [Int: String] {
        if hourLabels.isEmpty {
            var formatter = timeFormatter
            if timeFormatter.dateFormat.contains(where: { "abB".contains($0) }) {
                formatter = DateFormatter()
                formatter.calendar = timeFormatter.calendar
                formatter.timeZone = timeFormatter.timeZone
                formatter.locale = timeFormatter.locale
                formatter.setLocalizedDateFormatFromTemplate("ha")
            }
            for h in 0...23 { hourLabels[h] = formatter.string(from: hourDate(h, of: 0)) }
        }
        return hourLabels
    }

    func timeString(_ date: Date) -> String {
        refreshIfNeeded()
        return timeFormatter.string(from: date)
    }

    /// The widest start time this locale prints (e.g. "22:58" or "10:58 PM"), measured once.
    private func measureTimeWidth(_ text: TextCache) {
        guard timeWidth == 0 else { return }
        let sample = indexer.calendar.date(bySettingHour: 22, minute: 58, second: 0, of: indexer.startOfDay(0))
            ?? indexer.startOfDay(0)
        timeWidth = ceil(text.width(timeFormatter.string(from: sample), .time))
    }

    /// Now within the hour range of `today` (0…1), nil outside it.
    private func nowFraction(_ today: Int) -> Double? {
        let now = model.clock()
        let start = hourDate(hours.lowerBound, of: today), end = hourDate(hours.upperBound, of: today)
        let f = now.timeIntervalSince(start) / end.timeIntervalSince(start)
        return f >= 0 && f <= 1 ? f : nil
    }

    // MARK: Caches

    private func refreshIfNeeded() {
        if indexerGeneration != indexer.generation {
            // The time zone or locale changed: headers, formatters, week numbers and every day-keyed cache.
            indexerGeneration = indexer.generation
            timeFormatter = timeFormat.formatter(calendar: indexer.calendar)
            weekCalendar = Self.weekCalendar(base: indexer.calendar, firstWeekday: firstWeekday)
            headers.removeAll()
            hourLabels = [:]
            timeWidth = 0
            revision = -1  // clears the event caches below
            highlightsRevision = -1  // the highlight lookup is in the old zone's day indices
        }
        if prefs.highlightsRevision != highlightsRevision {
            highlightsRevision = prefs.highlightsRevision
            highlightList = prefs.highlights
            highlightIndex = HighlightIndex(highlightList, indexer: indexer)
            allDayKey = nil
            weekAllDay.removeAll(keepingCapacity: true)
        }
        let range = max(0, min(prefs.hourStart, 23))...max(1, min(prefs.hourEnd, 24))
        let validRange = range.lowerBound < range.upperBound ? range : 0...24
        let weekStart = model.firstWeekday
        if weekStart != firstWeekday {
            // Week starts and week numbers are in the cached headers.
            firstWeekday = weekStart
            weekCalendar = Self.weekCalendar(base: indexer.calendar, firstWeekday: weekStart)
            headers.removeAll(keepingCapacity: true)
        }
        if prefs.workDays != workDays {
            workDays = prefs.workDays
            headers.removeAll(keepingCapacity: true)
        }
        let format = prefs.timeFormat
        let formatChanged = format != timeFormat
        if formatChanged {
            // Event times (in the cached day contents), hour labels and the time column's width.
            timeFormat = format
            timeFormatter = format.formatter(calendar: indexer.calendar)
            hourLabels = [:]
            timeWidth = 0
        }
        guard formatChanged || calendars.revision != revision || validRange != hours || prefs.hiddenCalendars != hidden
        else { return }
        revision = calendars.revision
        hours = validRange
        hidden = prefs.hiddenCalendars
        contents.removeAll(keepingCapacity: true)
        slotContents.removeAll(keepingCapacity: true)
        allDayKey = nil
        weekAllDay.removeAll(keepingCapacity: true)
        paints = [:]
        donePaints = [:]
        highlightPaints = [:]
        for c in calendars.calendars {
            paints[c.id] = EventPaint(CGColor(srgbRed: c.color.r, green: c.color.g, blue: c.color.b, alpha: c.color.a))
        }
    }

    /// The shortest height a time-slot block is drawn at, as a fraction of the hour area: lanes are assigned on
    /// it so short items don't paint over a neighbour (`EventLayout.timedFrames`). Year zoom draws real extents.
    static func minSpan(level: DetailLevel, height: CGFloat) -> Double {
        guard height > 0 else { return 0 }
        switch level {
        case .density: return 0
        case .full: return Double((Theme.Slots.minBlock + Theme.Size.gridLine) / height)
        default: return Double((Theme.Slots.minTick + Theme.Size.gridLine) / height)
        }
    }

    private func content(_ day: Int, slots: Bool, minSpan: Double = 0) -> DayContent {
        let key = Int((minSpan * 1_000_000).rounded())
        if slots, let hit = slotContents[day], hit.minSpanKey == key { return hit }
        if !slots, let hit = contents[day] { return hit }
        let events = calendars.dayEvents(day)
        let items = events.timed.map { e in
            EventItem(id: e.id, title: e.title.isEmpty ? String(localized: "New Event") : e.title,
                      location: (e.location?.isEmpty ?? true) ? nil : e.location,
                      time: timeFormatter.string(from: e.start), paint: paint(e.calendarID, done: e.isDone),
                      isDone: e.isDone)
        }
        var frames: [String: TimedFrame] = [:]
        if slots {
            for f in EventLayout.timedFrames(events, hours: hours, indexer: indexer, minSpan: minSpan) {
                frames[f.eventID] = f
            }
        }
        let built = DayContent(timed: items, overlaps: EventLayout.overlapping(events.timed), frames: frames,
                               busyHours: calendars.busyHours(day), minSpanKey: slots ? key : 0)
        if slots { slotContents[day] = built } else { contents[day] = built }
        return built
    }

    private func header(_ day: Int) -> DayHeader {
        if let hit = headers[day] { return hit }
        let cal = indexer.calendar
        let date = indexer.startOfDay(day)
        let c = cal.dateComponents([.weekday, .day, .month], from: date)
        let weekday = c.weekday ?? 1
        let h = DayHeader(
            weekdayLetter: cal.veryShortWeekdaySymbols[weekday - 1],
            weekdayShort: cal.shortWeekdaySymbols[weekday - 1],
            monthShort: cal.shortMonthSymbols[(c.month ?? 1) - 1],
            date: String(c.day ?? 1),
            dayOfMonth: c.day ?? 1,
            isDayOff: !workDays.contains(weekday),
            isFirstWeekday: weekday == firstWeekday,
            weekOfYear: weekCalendar.component(.weekOfYear, from: date))
        if headers.count > 4000 { headers.removeAll(keepingCapacity: true) }
        headers[day] = h
        return h
    }

    private func allDayBars(_ visible: ClosedRange<Int>) -> (bars: [AllDayItem], rows: Int) {
        if allDayKey == visible { return allDayCache }
        allDayCache = buildAllDay(visible)
        allDayKey = visible
        return allDayCache
    }

    private func weekAllDayBars(_ week: ClosedRange<Int>) -> (bars: [AllDayItem], rows: Int) {
        if let hit = weekAllDay[week.lowerBound] { return hit }
        if weekAllDay.count > 400 { weekAllDay.removeAll(keepingCapacity: true) }
        // A closed tile keeps `Tiles.allDayMaxRows` rows: at most all but one go to pills, so events keep a row.
        let built = buildAllDay(week, pillRowCap: Theme.Tiles.allDayMaxRows - 1)
        weekAllDay[week.lowerBound] = built
        return built
    }

    private func buildAllDay(_ visible: ClosedRange<Int>, pillRowCap: Int = TimelineData.maxPillRows) -> (bars: [AllDayItem], rows: Int) {
        var seen = Set<String>()
        var events: [CalEvent] = []
        for d in visible {
            for e in calendars.dayEvents(d).allDay where seen.insert(e.id).inserted { events.append(e) }
        }
        let byID = Dictionary(events.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
        let bars = EventLayout.allDayRows(events, visible: visible, indexer: indexer)
        let items = bars.compactMap { b -> AllDayItem? in
            guard let e = byID[b.eventID] else { return nil }
            return AllDayItem(id: e.id, title: e.title, paint: paint(e.calendarID, done: e.isDone), firstDay: b.firstDay,
                              lastDay: b.lastDay, row: b.row, isDone: e.isDone)
        }
        // Highlight pills sit above the events' rows.
        let allPills = Highlights.bars(highlightList, visible: visible, indexer: indexer)
        // At most two rows of pills, so the events always keep a row; what doesn't fit is counted in a "+N" chip.
        let pills = allPills.filter { $0.row < pillRowCap }
        let hidden = allPills.count - pills.count
        let pillRows = (pills.map(\.row).max() ?? -1) + 1
        var pillItems = pills.map { b in
            AllDayItem(id: b.highlight.id.uuidString, title: b.highlight.label, paint: highlightPaint(b.highlight.color),
                       firstDay: b.firstDay, lastDay: b.lastDay, row: b.row, isHighlight: true)
        }
        if hidden > 0 {
            // In the free column of the last pill row, if there is one.
            let row = pillRows - 1
            let covered = pills.filter { $0.row == row }.flatMap { $0.firstDay...$0.lastDay }
            if let day = visible.first(where: { !covered.contains($0) }) {
                pillItems.append(AllDayItem(id: "highlights-more", title: "+\(hidden)", paint: highlightPaint(.gray),
                                            firstDay: day, lastDay: day, row: row, isHighlight: true))
            }
        }
        let shifted = items.map { i in
            AllDayItem(id: i.id, title: i.title, paint: i.paint, firstDay: i.firstDay, lastDay: i.lastDay,
                       row: i.row + pillRows, isDone: i.isDone)
        }
        let rows = (bars.map(\.row).max() ?? -1) + 1 + pillRows
        return (pillItems + shifted, rows)
    }

    /// Rows of highlight pills above the events' all-day rows.
    static let maxPillRows = 2

    private func highlightPaint(_ color: HighlightColor) -> EventPaint {
        if let hit = highlightPaints[color] { return hit }
        func cg(_ dark: Bool) -> CGColor { Theme.highlightColor(color, dark: dark).cgColor }
        let paint = EventPaint(light: cg(false), dark: cg(true))
        highlightPaints[color] = paint
        return paint
    }

    private func hourDate(_ hour: Int, of day: Int) -> Date {
        if hour >= 24 { return indexer.startOfDay(day + 1) }
        return indexer.calendar.date(bySettingHour: hour, minute: 0, second: 0, of: indexer.startOfDay(day))
            ?? indexer.startOfDay(day)
    }
}
