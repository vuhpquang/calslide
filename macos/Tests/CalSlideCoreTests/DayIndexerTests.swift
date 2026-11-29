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
