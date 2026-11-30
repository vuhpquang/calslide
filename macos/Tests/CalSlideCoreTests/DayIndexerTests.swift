import XCTest
@testable import CalSlideCore

final class DayIndexerTests: XCTestCase {
    private func berlin() -> (DayIndexer, Calendar) {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = TimeZone(identifier: "Europe/Berlin")!
        return (DayIndexer(calendar: cal), cal)
    }

    func testIndexRoundTripsAcrossDST() {
        let (ix, cal) = berlin()
        let first = cal.date(from: DateComponents(year: 2026, month: 1, day: 1))!
        let d0 = ix.index(of: first)
        for offset in 0..<365 {
            let d = d0 + offset
            XCTAssertEqual(ix.index(of: ix.startOfDay(d)), d, "day \(d)")
        }
        let spring = ix.index(of: cal.date(from: DateComponents(year: 2026, month: 3, day: 29))!)
        let autumn = ix.index(of: cal.date(from: DateComponents(year: 2026, month: 10, day: 25))!)
        let sr = ix.dayRange(spring), ar = ix.dayRange(autumn)
        XCTAssertEqual(sr.upperBound.timeIntervalSince(sr.lowerBound), 23 * 3600)
        XCTAssertEqual(ar.upperBound.timeIntervalSince(ar.lowerBound), 25 * 3600)
    }

    func testDayZeroIs2001() {
        let (ix, _) = berlin()
        let c = ix.components(0)
        XCTAssertEqual([c.year, c.month, c.day], [2001, 1, 1])
    }
}

final class DayIndexerUpdateTests: XCTestCase {
    private func calendar(_ tz: String) -> Calendar {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = TimeZone(identifier: tz)!
        return c
    }

    func testUpdateChangesEveryCopyAndBumpsTheGeneration() {
        let a = DayIndexer(calendar: calendar("Asia/Ho_Chi_Minh"))
        let copy = a
        let instant = calendar("UTC").date(from: DateComponents(year: 2026, month: 12, day: 9, hour: 20))!
        let g = a.generation
        let before = a.index(of: instant)  // 21 Dec 3 am in Ho Chi Minh: the 10th
        XCTAssertEqual(CalendarDate(day: before, indexer: a).string, "2026-12-10")
        a.update(calendar: calendar("America/Los_Angeles"))
        XCTAssertGreaterThan(copy.generation, g, "copies see the change")
        XCTAssertEqual(CalendarDate(day: copy.index(of: instant), indexer: copy).string, "2026-12-09")
        XCTAssertEqual(copy.calendar.timeZone.identifier, "America/Los_Angeles")
        // Day starts were rebuilt for the new zone, not served from the old cache.
        let day = copy.index(of: instant)
        XCTAssertEqual(copy.startOfDay(day), calendar("America/Los_Angeles").startOfDay(for: instant))
    }

    func testHighlightsKeepTheirDatesAfterAZoneChange() {
        let ix = DayIndexer(calendar: calendar("Asia/Ho_Chi_Minh"))
        let h = Highlight(label: "a", color: .red, start: CalendarDate(string: "2026-12-10")!, end: CalendarDate(string: "2026-12-12")!)
        let index = HighlightIndex([h], indexer: ix)
        XCTAssertNotNil(index.tint(on: h.start.dayIndex(indexer: ix)))
        ix.update(calendar: calendar("Pacific/Auckland"))
        // The old lookup is in the old zone's indices; rebuilding gives the same dates in the new ones.
        let rebuilt = HighlightIndex([h], indexer: ix)
        XCTAssertEqual((h.start.dayIndex(indexer: ix)...h.end.dayIndex(indexer: ix)).count, 3)
        XCTAssertNotNil(rebuilt.tint(on: h.start.dayIndex(indexer: ix)))
        XCTAssertEqual(CalendarDate(day: h.start.dayIndex(indexer: ix), indexer: ix).string, "2026-12-10")
    }
}
