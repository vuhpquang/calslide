import XCTest
@testable import CalSlideCore

final class DaySummaryTests: XCTestCase {
    private func makeIndexer(_ tz: String = "Asia/Ho_Chi_Minh") -> DayIndexer {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = TimeZone(identifier: tz)!
        return DayIndexer(calendar: cal)
    }

    private let indexer = DayIndexer(calendar: {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = TimeZone(identifier: "Asia/Ho_Chi_Minh")!
        return c
    }())

    private var day: Int { indexer.index(of: date(2026, 12, 9, 0, 0)) }  // a Wednesday

    private func date(_ y: Int, _ m: Int, _ d: Int, _ h: Int, _ min: Int, ix: DayIndexer? = nil) -> Date {
        let i = ix ?? indexer
        return i.calendar.date(from: DateComponents(year: y, month: m, day: d, hour: h, minute: min))!
    }

    private func ev(_ id: String, cal: String = "work", _ start: Date, _ end: Date, allDay: Bool = false,
                    done: Bool = false) -> CalEvent {
        CalEvent(id: id, calendarID: cal, title: id, start: start, end: end, isAllDay: allDay, location: nil,
                 notes: nil, url: nil, attendees: [], calendarURL: nil, isDone: done)
    }

    private func info(_ id: String, _ title: String) -> CalendarInfo {
        CalendarInfo(id: id, title: title, color: RGBA(r: 0, g: 0, b: 0), sourceID: "s", sourceTitle: "S")
    }

    private var calendars: [String: CalendarInfo] {
        ["work": info("work", "Work"), "home": info("home", "Home"), "zentask:inbox": info("zentask:inbox", "Inbox")]
    }

    private func make(_ events: [CalEvent], isWorkDay: Bool = true, wt: WorkingTime = .standard,
                      ix: DayIndexer? = nil, day d: Int? = nil) -> DaySummary {
        DaySummary.make(day: d ?? day, events: events, calendars: calendars, workingTime: wt,
                        isWorkDay: isWorkDay, indexer: ix ?? indexer)
    }

    private func items(_ s: DaySummary) -> [DaySummary.Item] {
        s.timed.compactMap { if case .item(let i) = $0 { return i } else { return nil } }
    }

    private func frees(_ s: DaySummary) -> [Range<Date>] {
        s.timed.compactMap { if case .free(let r) = $0 { return r } else { return nil } }
    }

    func testEmptyWorkDayIsAllFree() {
        let s = make([])
        XCTAssertEqual(s.busyMinutes, 0)
        XCTAssertEqual(s.freeWorkMinutes, 540)
        XCTAssertEqual(s.eventCount, 0)
        XCTAssertEqual(s.taskCount, 0)
        XCTAssertTrue(s.timed.isEmpty)
        XCTAssertTrue(s.allDay.isEmpty)
        XCTAssertTrue(s.byCalendar.isEmpty)
    }

    func testBusyIsUnionOfOverlaps() {
        // 10:00–11:30 and 11:00–12:00 → 120 busy, not 150.
        let s = make([ev("a", date(2026, 12, 9, 10, 0), date(2026, 12, 9, 11, 30)),
                      ev("b", date(2026, 12, 9, 11, 0), date(2026, 12, 9, 12, 0))])
        XCTAssertEqual(s.busyMinutes, 120)
        XCTAssertEqual(s.freeWorkMinutes, 540 - 120)
        XCTAssertEqual(s.eventCount, 2)
    }

    func testNestedEventCountsOnce() {
        let s = make([ev("a", date(2026, 12, 9, 10, 0), date(2026, 12, 9, 13, 0)),
                      ev("b", date(2026, 12, 9, 11, 0), date(2026, 12, 9, 12, 0))])
        XCTAssertEqual(s.busyMinutes, 180)
    }

    func testMidnightCrossingIsClippedToTheDay() {
        // Starts the day before 22:00, ends 01:00 on the day: 60 min on this day.
        let e = ev("late", date(2026, 12, 8, 22, 0), date(2026, 12, 9, 1, 0))
        let s = make([e])
        XCTAssertEqual(s.busyMinutes, 60)
        // Outside working hours, so free time is untouched.
        XCTAssertEqual(s.freeWorkMinutes, 540)
        let item = items(s).first!
        XCTAssertEqual(item.start, indexer.startOfDay(day))
        XCTAssertEqual(item.end, date(2026, 12, 9, 1, 0))
        XCTAssertTrue(item.continuesBefore)
        XCTAssertFalse(item.continuesAfter)
        // The previous day sees the other half.
        let prev = make([e], day: day - 1)
        XCTAssertEqual(prev.busyMinutes, 120)
        XCTAssertTrue(items(prev).first!.continuesAfter)
    }

    func testEventEndingAtMidnightIsNotOnTheNextDay() {
        let e = ev("x", date(2026, 12, 8, 22, 0), indexer.startOfDay(day))
        XCTAssertEqual(make([e]).eventCount, 0)
    }

    func testZeroLengthEventIsListedButNotBusy() {
        let t = date(2026, 12, 9, 10, 0)
        let s = make([ev("z", t, t)])
        XCTAssertEqual(s.eventCount, 1)
        XCTAssertEqual(s.busyMinutes, 0)
        XCTAssertEqual(items(s).count, 1)
        XCTAssertEqual(s.freeWorkMinutes, 540)
    }

    func testGapsOnlyInsideWorkHoursAndAtLeastThirtyMinutes() {
        // 08:00–09:30 (starts before work), 10:00–11:00 (30 min gap 09:30–10:00), 11:20–17:00 (20 min gap: no),
        // 17:00–17:20 busy-adjacent, then free 17:20–18:00 (40 min), and nothing after 18:00.
        let s = make([ev("a", date(2026, 12, 9, 8, 0), date(2026, 12, 9, 9, 30)),
                      ev("b", date(2026, 12, 9, 10, 0), date(2026, 12, 9, 11, 0)),
                      ev("c", date(2026, 12, 9, 11, 20), date(2026, 12, 9, 17, 20))])
        let g = frees(s)
        XCTAssertEqual(g, [date(2026, 12, 9, 9, 30)..<date(2026, 12, 9, 10, 0),
                           date(2026, 12, 9, 17, 20)..<date(2026, 12, 9, 18, 0)])
        // Busy inside work: 9:00–9:30 (30) + 60 + 360 = 450 → free 90 (includes the 20-minute sliver).
        XCTAssertEqual(s.freeWorkMinutes, 540 - 450)
    }

    func testGapsSitBetweenItemsInTimeOrder() {
        let s = make([ev("a", date(2026, 12, 9, 10, 0), date(2026, 12, 9, 11, 0)),
                      ev("b", date(2026, 12, 9, 12, 0), date(2026, 12, 9, 13, 0))])
        let kinds: [String] = s.timed.map {
            switch $0 {
            case .item(let i): return i.event.id
            case .free: return "free"
            }
        }
        XCTAssertEqual(kinds, ["free", "a", "free", "b", "free"])
    }

    func testOverlappingItemsLeaveNoGapBetweenThem() {
        let s = make([ev("a", date(2026, 12, 9, 10, 0), date(2026, 12, 9, 12, 0)),
                      ev("b", date(2026, 12, 9, 11, 0), date(2026, 12, 9, 14, 0))])
        XCTAssertEqual(frees(s), [date(2026, 12, 9, 9, 0)..<date(2026, 12, 9, 10, 0),
                                  date(2026, 12, 9, 14, 0)..<date(2026, 12, 9, 18, 0)])
    }

    func testDayOffHasNoFreeTimeAndNoGaps() {
        let s = make([ev("a", date(2026, 12, 9, 10, 0), date(2026, 12, 9, 11, 0))], isWorkDay: false)
        XCTAssertNil(s.freeWorkMinutes)
        XCTAssertEqual(s.busyMinutes, 60)
        XCTAssertTrue(frees(s).isEmpty)
        XCTAssertEqual(s.timed.count, 1)
    }

    func testAllDayItemsDoNotCountAsBusy() {
        let start = indexer.startOfDay(day)
        let s = make([ev("holiday", start, indexer.startOfDay(day + 1), allDay: true)])
        XCTAssertEqual(s.allDay.count, 1)
        XCTAssertEqual(s.busyMinutes, 0)
        XCTAssertEqual(s.eventCount, 1)
        XCTAssertEqual(s.freeWorkMinutes, 540)
        XCTAssertTrue(s.timed.isEmpty)
    }

    func testSpanningAllDayEventKnowsItsDayNumber() {
        // Mon 7 – Wed 9 (end = end of the last day, EventKit style).
        let e = ev("trip", date(2026, 12, 7, 0, 0), date(2026, 12, 9, 23, 59), allDay: true)
        let item = make([e]).allDay.first!
        XCTAssertEqual(item.dayNumber, 3)
        XCTAssertEqual(item.dayCount, 3)
        XCTAssertTrue(item.isSpanning)
        let first = make([e], day: day - 2).allDay.first!
        XCTAssertEqual(first.dayNumber, 1)
        // End as the next midnight (exclusive) gives the same count.
        let e2 = ev("trip2", date(2026, 12, 7, 0, 0), date(2026, 12, 10, 0, 0), allDay: true)
        XCTAssertEqual(make([e2]).allDay.first!.dayCount, 3)
        // A single-day all-day event is not spanning.
        let single = ev("one", date(2026, 12, 9, 0, 0), date(2026, 12, 10, 0, 0), allDay: true)
        XCTAssertFalse(make([single]).allDay.first!.isSpanning)
    }

    func testZenTaskItemsAreTasksAndDoneOnesAreNotBusy() {
        let open = ev("t1", cal: "zentask:inbox", date(2026, 12, 9, 10, 0), date(2026, 12, 9, 11, 0))
        let done = ev("t2", cal: "zentask:inbox", date(2026, 12, 9, 14, 0), date(2026, 12, 9, 15, 0), done: true)
        let allDayTask = ev("t3", cal: "zentask:inbox", date(2026, 12, 9, 0, 0), date(2026, 12, 10, 0, 0), allDay: true)
        let meeting = ev("m", date(2026, 12, 9, 12, 0), date(2026, 12, 9, 12, 30))
        let s = make([open, done, allDayTask, meeting])
        XCTAssertEqual(s.taskCount, 3)
        XCTAssertEqual(s.eventCount, 1)
        XCTAssertEqual(s.tasks.map(\.event.id).sorted(), ["t1", "t2", "t3"])
        XCTAssertEqual(s.busyMinutes, 60 + 30)  // open task + meeting; the done task is not busy
        XCTAssertTrue(s.tasks.first { $0.event.id == "t2" }!.isDone)
        // The done task does not split a gap: 12:30–18:00 minus nothing → one gap 12:30–18:00.
        XCTAssertTrue(frees(s).contains(date(2026, 12, 9, 12, 30)..<date(2026, 12, 9, 18, 0)))
        // Tasks also show in the all-day / schedule lists, flagged.
        XCTAssertTrue(s.allDay.first!.isTask)
        XCTAssertEqual(items(s).filter(\.isTask).count, 2)
    }

    func testByCalendarMostFirstThenTitle() {
        let s = make([ev("a", cal: "home", date(2026, 12, 9, 10, 0), date(2026, 12, 9, 11, 0)),
                      ev("b", cal: "work", date(2026, 12, 9, 12, 0), date(2026, 12, 9, 13, 0)),
                      ev("c", cal: "work", date(2026, 12, 9, 14, 0), date(2026, 12, 9, 15, 0)),
                      ev("d", cal: "zentask:inbox", date(2026, 12, 9, 16, 0), date(2026, 12, 9, 17, 0)),
                      ev("e", cal: "gone", date(2026, 12, 9, 16, 0), date(2026, 12, 9, 17, 0))])
        XCTAssertEqual(s.byCalendar.map { $0.calendar.id }, ["work", "home", "zentask:inbox"])
        XCTAssertEqual(s.byCalendar.map { $0.count }, [2, 1, 1])
    }

    func testEventsOutsideTheDayAreIgnored() {
        let s = make([ev("other", date(2026, 12, 10, 10, 0), date(2026, 12, 10, 11, 0))])
        XCTAssertEqual(s.eventCount, 0)
    }

    func testDSTShortDayUsesRealMinutes() {
        // America/Santiago springs forward 2026-09-06 at 00:00 (midnight → 01:00): the day has 23 hours.
        let ix = makeIndexer("America/Santiago")
        let d = ix.index(of: date(2026, 9, 6, 12, 0, ix: ix))
        XCTAssertEqual(ix.dayRange(d).upperBound.timeIntervalSince(ix.dayRange(d).lowerBound), 23 * 3600)
        let e = ev("a", date(2026, 9, 6, 10, 0, ix: ix), date(2026, 9, 6, 11, 0, ix: ix))
        let s = make([e], ix: ix, day: d)
        XCTAssertEqual(s.busyMinutes, 60)
        XCTAssertEqual(s.freeWorkMinutes, 480)
        // A midnight-crossing event that ends at 02:00 local on the short day: 1 real hour (01:00–02:00).
        let c = ev("c", date(2026, 9, 5, 22, 0, ix: ix), date(2026, 9, 6, 2, 0, ix: ix))
        XCTAssertEqual(make([c], ix: ix, day: d).busyMinutes, 60)
    }
}

extension DaySummaryTests {
    func testNoGapsWhenNothingOpenOverlapsWorkHours() {
        // A lone 07:00–08:00 call, and a done task at 10:00: no "Free" rows; the free line carries it.
        let call = ev("call", date(2026, 12, 9, 7, 0), date(2026, 12, 9, 8, 0))
        let done = ev("t", cal: "zentask:inbox", date(2026, 12, 9, 10, 0), date(2026, 12, 9, 11, 0), done: true)
        let s = make([call, done])
        XCTAssertTrue(frees(s).isEmpty)
        XCTAssertEqual(s.timed.count, 2)
        XCTAssertEqual(s.freeWorkMinutes, 540)
    }

    func testWorkEndAtMidnightAndStartAtZero() {
        let wt = WorkingTime(days: [4], start: 0, end: 1440)
        let s = make([ev("a", date(2026, 12, 9, 10, 0), date(2026, 12, 9, 11, 0))], wt: wt)
        XCTAssertEqual(s.freeWorkMinutes, 1440 - 60)
        XCTAssertEqual(frees(s), [date(2026, 12, 9, 0, 0)..<date(2026, 12, 9, 10, 0),
                                  date(2026, 12, 9, 11, 0)..<indexer.startOfDay(day + 1)])
    }

    func testWorkEndAtMidnightOnDSTLongAndShortDays() {
        let ix = makeIndexer("America/Santiago")
        let wt = WorkingTime(days: Set(1...7), start: 0, end: 1440)
        let short = ix.index(of: date(2026, 9, 6, 12, 0, ix: ix))  // 23 h, midnight does not exist
        XCTAssertEqual(make([], wt: wt, ix: ix, day: short).freeWorkMinutes, 23 * 60)
        let long = ix.index(of: date(2026, 4, 5, 12, 0, ix: ix))   // 25 h on the fall-back day
        let hours = ix.dayRange(long).upperBound.timeIntervalSince(ix.dayRange(long).lowerBound) / 3600
        XCTAssertEqual(make([], wt: wt, ix: ix, day: long).freeWorkMinutes, Int(hours * 60))
    }

    func testGapOfThirtyShowsAndTwentyNineDoesNot() {
        let s30 = make([ev("a", date(2026, 12, 9, 9, 0), date(2026, 12, 9, 10, 0)),
                        ev("b", date(2026, 12, 9, 10, 30), date(2026, 12, 9, 18, 0))])
        XCTAssertEqual(frees(s30), [date(2026, 12, 9, 10, 0)..<date(2026, 12, 9, 10, 30)])
        let s29 = make([ev("a", date(2026, 12, 9, 9, 0), date(2026, 12, 9, 10, 0)),
                        ev("b", date(2026, 12, 9, 10, 29), date(2026, 12, 9, 18, 0))])
        XCTAssertTrue(frees(s29).isEmpty)
        // 29 min 31 s must not round up to a shown gap.
        let a = date(2026, 12, 9, 10, 0).addingTimeInterval(29 * 60 + 31)
        let s2931 = make([ev("a", date(2026, 12, 9, 9, 0), date(2026, 12, 9, 10, 0)),
                          ev("b", a.addingTimeInterval(0), date(2026, 12, 9, 18, 0))])
        XCTAssertTrue(frees(s2931).isEmpty)
    }
}

extension DaySummaryTests {
    func testEveryItemIsListedExactlyOnce() {
        let meeting = ev("m", date(2026, 12, 9, 10, 0), date(2026, 12, 9, 11, 0))
        let holiday = ev("h", date(2026, 12, 9, 0, 0), date(2026, 12, 10, 0, 0), allDay: true)
        let openTask = ev("t1", cal: "zentask:inbox", date(2026, 12, 9, 14, 0), date(2026, 12, 9, 15, 0))
        let doneTask = ev("t2", cal: "zentask:inbox", date(2026, 12, 9, 9, 0), date(2026, 12, 9, 9, 30), done: true)
        let allDayTask = ev("t3", cal: "zentask:inbox", date(2026, 12, 9, 0, 0), date(2026, 12, 10, 0, 0), allDay: true)
        let s = make([meeting, holiday, openTask, doneTask, allDayTask])
        XCTAssertEqual(s.allDayEvents.map(\.event.id), ["h"])
        XCTAssertEqual(items(DaySummary.makeSchedule(s)).map(\.event.id), ["m", "t1"])
        XCTAssertEqual(s.extraTasks.map(\.event.id).sorted(), ["t2", "t3"])
        XCTAssertEqual(s.listedItems.map(\.event.id).sorted(), ["h", "m", "t1", "t2", "t3"])
        XCTAssertEqual(Set(s.listedItems.map(\.event.id)).count, s.listedItems.count)
        XCTAssertFalse(s.isEmpty)
    }

    func testEmptyDayAndDurationText() {
        XCTAssertTrue(make([]).isEmpty)
        XCTAssertEqual(DurationText.format(minutes: 270), "4 h 30 min")
        XCTAssertEqual(DurationText.format(minutes: 180), "3 h")
        XCTAssertEqual(DurationText.format(minutes: 45), "45 min")
        XCTAssertEqual(DurationText.format(minutes: 0), "0 min")
    }
}

private extension DaySummary {
    static func makeSchedule(_ s: DaySummary) -> DaySummary {
        DaySummary(day: s.day, allDay: s.allDay, timed: s.schedule, tasks: s.tasks, byCalendar: s.byCalendar,
                   busyMinutes: s.busyMinutes, freeWorkMinutes: s.freeWorkMinutes, eventCount: s.eventCount,
                   taskCount: s.taskCount)
    }
}
