import XCTest
@testable import CalSlideCore

final class EventLayoutTests: XCTestCase {
    private var cal: Calendar = {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = TimeZone(identifier: "Europe/Berlin")!
        return c
    }()
    private var ix: DayIndexer { DayIndexer(calendar: cal) }

    private func date(_ y: Int, _ m: Int, _ d: Int, _ h: Int = 0, _ mi: Int = 0) -> Date {
        cal.date(from: DateComponents(year: y, month: m, day: d, hour: h, minute: mi))!
    }

    private func ev(_ id: String, _ s: Date, _ e: Date, allDay: Bool = false) -> CalEvent {
        CalEvent(id: id, calendarID: "c", title: id, start: s, end: e, isAllDay: allDay,
                 location: nil, notes: nil, url: nil, attendees: [], calendarURL: nil)
    }

    func testOvernightEventInBothDays() {
        let e = ev("n", date(2026, 5, 10, 22), date(2026, 5, 11, 2))
        let d = ix.index(of: date(2026, 5, 10))
        let by = EventLayout.bucket([e], days: d...(d + 1), indexer: ix)
        let f0 = EventLayout.timedFrames(by[d]!, hours: 0...24, indexer: ix)
        let f1 = EventLayout.timedFrames(by[d + 1]!, hours: 0...24, indexer: ix)
        XCTAssertEqual(f0.count, 1)
        XCTAssertEqual(f0[0].top, 22.0 / 24, accuracy: 1e-9)
        XCTAssertEqual(f0[0].bottom, 1.0, accuracy: 1e-9)
        XCTAssertEqual(f1[0].top, 0, accuracy: 1e-9)
        XCTAssertEqual(f1[0].bottom, 2.0 / 24, accuracy: 1e-9)
    }

    func testDSTDayPositions() {
        let e = ev("d", date(2026, 3, 29, 3), date(2026, 3, 29, 4))
        let d = ix.index(of: date(2026, 3, 29))
        let by = EventLayout.bucket([e], days: d...d, indexer: ix)
        let f = EventLayout.timedFrames(by[d]!, hours: 0...24, indexer: ix)
        XCTAssertEqual(f[0].top, 2.0 / 23, accuracy: 1e-9)
        XCTAssertEqual(f[0].bottom, 3.0 / 23, accuracy: 1e-9)
    }

    func testBucketAcrossDSTWeekend() {
        let first = ix.index(of: date(2026, 3, 27))
        let events = [ev("a", date(2026, 3, 29, 1), date(2026, 3, 29, 1, 30)),
                      ev("b", date(2026, 3, 30, 0, 30), date(2026, 3, 30, 1)),
                      ev("c", date(2026, 4, 1, 12), date(2026, 4, 1, 13))]
        let by = EventLayout.bucket(events, days: first...(first + 5), indexer: ix)
        XCTAssertEqual(by[first + 2]?.timed.map(\.id), ["a"])
        XCTAssertEqual(by[first + 3]?.timed.map(\.id), ["b"])
        XCTAssertEqual(by[first + 5]?.timed.map(\.id), ["c"])
        XCTAssertEqual(by.count, 3)
    }

    func testBucketRangesMatchCalendarInTrickyZones() {
        for id in ["Europe/Berlin", "America/Santiago", "America/Havana", "Africa/Cairo"] {
            var c = Calendar(identifier: .gregorian)
            c.timeZone = TimeZone(identifier: id)!
            let indexer = DayIndexer(calendar: c)
            let first = indexer.index(of: c.date(from: DateComponents(year: 2026, month: 1, day: 1))!)
            let days = first...(first + 364)
            var events: [CalEvent] = []
            for d in days {
                let s = indexer.startOfDay(d).addingTimeInterval(5 * 3600 + 60)  // inside day d in every zone
                events.append(CalEvent(id: "e\(d)", calendarID: "c", title: "", start: s,
                                       end: s.addingTimeInterval(1800), isAllDay: false, location: nil,
                                       notes: nil, url: nil, attendees: [], calendarURL: nil))
            }
            let by = EventLayout.bucket(events, days: days, indexer: indexer)
            XCTAssertEqual(by.count, days.count, id)
            for e in events {
                let d = indexer.index(of: e.start)
                XCTAssertEqual(by[d]?.timed.map(\.id), [e.id], "\(id) day \(d)")
                XCTAssertEqual(by[d]?.range, indexer.dayRange(d), "\(id) day \(d)")
            }
        }
    }

    func testEventEndingAtMidnightStaysInOneDay() {
        let e = ev("m", date(2026, 5, 10, 22), date(2026, 5, 11))
        let d = ix.index(of: date(2026, 5, 10))
        let by = EventLayout.bucket([e], days: d...(d + 1), indexer: ix)
        XCTAssertEqual(by[d]?.timed.map(\.id), ["m"])
        XCTAssertNil(by[d + 1])
    }

    func testZeroLengthEventOnItsStartDayOnly() {
        let e = ev("z", date(2026, 5, 11), date(2026, 5, 11))
        let d = ix.index(of: date(2026, 5, 11))
        let by = EventLayout.bucket([e], days: (d - 1)...(d + 1), indexer: ix)
        XCTAssertEqual(by[d]?.timed.map(\.id), ["z"])
        XCTAssertNil(by[d - 1])
        XCTAssertNil(by[d + 1])
    }

    func testDayEventsSortsUnsortedInput() {
        let a = ev("A", date(2026, 5, 10, 9), date(2026, 5, 10, 10))
        let b = ev("B", date(2026, 5, 10, 9), date(2026, 5, 10, 12))
        let d = ix.index(of: date(2026, 5, 10))
        let de = DayEvents(day: d, allDay: [], timed: [a, b])
        XCTAssertEqual(de.timed.map(\.id), ["B", "A"])
    }

    func testLanes() {
        let a = ev("A", date(2026, 5, 10, 9), date(2026, 5, 10, 11))
        let b = ev("B", date(2026, 5, 10, 10), date(2026, 5, 10, 12))
        let c = ev("C", date(2026, 5, 10, 11), date(2026, 5, 10, 12))
        let d = ix.index(of: date(2026, 5, 10))
        let by = EventLayout.bucket([c, b, a], days: d...d, indexer: ix)
        let f = Dictionary(uniqueKeysWithValues:
            EventLayout.timedFrames(by[d]!, hours: 0...24, indexer: ix).map { ($0.eventID, $0) })
        XCTAssertEqual(f["A"]?.lane, 0)
        XCTAssertEqual(f["B"]?.lane, 1)
        XCTAssertEqual(f["C"]?.lane, 0)
        XCTAssertEqual(f.values.map(\.laneCount), [2, 2, 2])
    }

    func testOverlapIgnoresTouching() {
        let a = ev("a", date(2026, 5, 10, 9), date(2026, 5, 10, 10))
        let b = ev("b", date(2026, 5, 10, 10), date(2026, 5, 10, 11))
        XCTAssertEqual(EventLayout.overlapping([a, b]), [])
        let c = ev("c", date(2026, 5, 10, 9), date(2026, 5, 10, 10, 30))
        XCTAssertEqual(EventLayout.overlapping([c, b]), ["c", "b"])
    }

    func testHourRangeClips() {
        let a = ev("a", date(2026, 5, 10, 6), date(2026, 5, 10, 9))
        let b = ev("b", date(2026, 5, 10, 21), date(2026, 5, 10, 22))
        let d = ix.index(of: date(2026, 5, 10))
        let by = EventLayout.bucket([a, b], days: d...d, indexer: ix)
        let f = EventLayout.timedFrames(by[d]!, hours: 8...20, indexer: ix)
        XCTAssertEqual(f.count, 1)
        XCTAssertEqual(f[0].eventID, "a")
        XCTAssertEqual(f[0].top, 0, accuracy: 1e-9)
        XCTAssertEqual(f[0].bottom, 1.0 / 12, accuracy: 1e-9)
    }

    func testAllDayRows() {
        let d = ix.index(of: date(2026, 5, 10))
        let long = ev("long", date(2026, 5, 10), date(2026, 5, 13), allDay: true)
        let short = ev("short", date(2026, 5, 11), date(2026, 5, 12), allDay: true)
        let before = ev("before", date(2026, 5, 8), date(2026, 5, 11), allDay: true)
        let bars = EventLayout.allDayRows([long, short], visible: d...(d + 5), indexer: ix)
        XCTAssertEqual(bars, [
            AllDayBar(eventID: "long", firstDay: d, lastDay: d + 2, row: 0),
            AllDayBar(eventID: "short", firstDay: d + 1, lastDay: d + 1, row: 1),
        ])
        let clipped = EventLayout.allDayRows([before], visible: d...(d + 5), indexer: ix)
        XCTAssertEqual(clipped, [AllDayBar(eventID: "before", firstDay: d, lastDay: d, row: 0)])
    }

    func testDetailThresholds() {
        XCTAssertEqual(DetailLevel.forColumnWidth(200), .full)
        XCTAssertEqual(DetailLevel.forColumnWidth(80), .title)
        XCTAssertEqual(DetailLevel.forColumnWidth(10), .tick)
        XCTAssertEqual(DetailLevel.forColumnWidth(3), .density)
        XCTAssertLessThan(DetailLevel.density, DetailLevel.full)
    }

    // MARK: minSpan (lanes on the drawn height)

    private func touchingPair() -> (DayEvents, Int) {
        let a = ev("a", date(2026, 5, 10, 9), date(2026, 5, 10, 9, 30))
        let b = ev("b", date(2026, 5, 10, 9, 30), date(2026, 5, 10, 9, 45))
        let d = ix.index(of: date(2026, 5, 10))
        return (EventLayout.bucket([a, b], days: d...d, indexer: ix)[d]!, d)
    }

    func testTouchingShortItemsShareALaneByDefault() {
        let (day, _) = touchingPair()
        let f = EventLayout.timedFrames(day, hours: 6...12, indexer: ix)
        XCTAssertEqual(f.map(\.lane), [0, 0])
        XCTAssertEqual(f.map(\.laneCount), [1, 1])
    }

    func testSmallHourHeightPutsTouchingItemsInSeparateLanes() {
        // 130 pt for 6 h with a 17 pt drawn minimum: 17 / 130 of the range is about 47 minutes.
        let (day, _) = touchingPair()
        let f = EventLayout.timedFrames(day, hours: 6...12, indexer: ix, minSpan: 17.0 / 130)
        XCTAssertEqual(f.map(\.lane), [0, 1])
        XCTAssertEqual(f.map(\.laneCount), [2, 2])
        XCTAssertEqual(f[0].bottom - f[0].top, 0.5 / 6, accuracy: 1e-9, "top and bottom stay the real extent")
    }

    func testLargeHourHeightKeepsThemInOneLane() {
        // 17 / 1200 of 6 h is about 5 minutes: shorter than the items, so touching still shares a lane.
        let (day, _) = touchingPair()
        let f = EventLayout.timedFrames(day, hours: 6...12, indexer: ix, minSpan: 17.0 / 1200)
        XCTAssertEqual(f.map(\.lane), [0, 0])
        XCTAssertEqual(f.map(\.laneCount), [1, 1])
    }

    func testMinSpanLeavesDistantItemsAlone() {
        let a = ev("a", date(2026, 5, 10, 9), date(2026, 5, 10, 9, 30))
        let b = ev("b", date(2026, 5, 10, 11), date(2026, 5, 10, 11, 30))
        let d = ix.index(of: date(2026, 5, 10))
        let day = EventLayout.bucket([a, b], days: d...d, indexer: ix)[d]!
        let f = EventLayout.timedFrames(day, hours: 6...12, indexer: ix, minSpan: 17.0 / 130)
        XCTAssertEqual(f.map(\.laneCount), [1, 1])
    }
}
