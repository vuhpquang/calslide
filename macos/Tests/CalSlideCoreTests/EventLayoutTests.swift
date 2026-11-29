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
                 location: nil, notes: nil, url: nil, attendees: [], externalID: nil)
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
}
