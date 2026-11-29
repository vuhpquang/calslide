import XCTest
@testable import CalSlideCore

final class TimeSpanTests: XCTestCase {
    func testZoomKeepsAnchorDate() {
        let s = TimeSpan(start: 100, dayCount: 30)
        let z = s.zoomed(by: 0.5, anchor: 0.25)
        XCTAssertEqual(z.dayCount, 15, accuracy: 1e-9)
        XCTAssertEqual(z.start + 0.25 * z.dayCount, s.start + 0.25 * s.dayCount, accuracy: 1e-9)
    }

    func testZoomClamps() {
        let s = TimeSpan(start: 100, dayCount: 30)
        for anchor in [0.0, 0.25, 1.0] {
            let a = s.start + anchor * s.dayCount
            let lo = s.zoomed(by: 0.01, anchor: anchor)
            XCTAssertEqual(lo.dayCount, 7, accuracy: 1e-9)
            XCTAssertEqual(lo.start + anchor * lo.dayCount, a, accuracy: 1e-9)
            let hi = s.zoomed(by: 100, anchor: anchor)
            XCTAssertEqual(hi.dayCount, 366, accuracy: 1e-9)
            XCTAssertEqual(hi.start + anchor * hi.dayCount, a, accuracy: 1e-9)
        }
        let z0 = s.zoomed(by: 0.5, anchor: 0)
        XCTAssertEqual(z0.start, s.start, accuracy: 1e-9)
        let z1 = s.zoomed(by: 0.5, anchor: 1)
        XCTAssertEqual(z1.end, s.end, accuracy: 1e-9)
    }

    func testZoomClampsAnchorToView() {
        let s = TimeSpan(start: 100, dayCount: 30)
        XCTAssertEqual(s.zoomed(by: 0.5, anchor: -0.5), s.zoomed(by: 0.5, anchor: 0))
        XCTAssertEqual(s.zoomed(by: 0.5, anchor: 1.7), s.zoomed(by: 0.5, anchor: 1))
    }

    func testPagedMovesByWholeSpan() {
        let s = TimeSpan(start: 100, dayCount: 30)
        XCTAssertEqual(s.paged(1).start, 130)
        XCTAssertEqual(s.paged(-1).start, 70)
        XCTAssertEqual(s.panned(byDays: 2.5).start, 102.5)
    }

    func testCenteredAndVisibleDays() {
        let s = TimeSpan(start: 0, dayCount: 10).centered(on: 50)
        XCTAssertEqual(s.dayCount, 10)
        XCTAssertEqual(s.start + s.dayCount / 2, 50.5, accuracy: 1e-9)
        XCTAssertEqual(TimeSpan(start: 10.5, dayCount: 7).visibleDays, 10...17)
        XCTAssertEqual(TimeSpan(start: 10, dayCount: 7).visibleDays, 10...16)
    }

    func testMonthContaining() {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = TimeZone(identifier: "Europe/Berlin")!
        let ix = DayIndexer(calendar: cal)
        let d = ix.index(of: cal.date(from: DateComponents(year: 2026, month: 12, day: 17))!)
        let m = TimeSpan.month(containing: d, indexer: ix)
        let first = ix.index(of: cal.date(from: DateComponents(year: 2026, month: 12, day: 1))!)
        XCTAssertEqual(m.start, Double(first))
        XCTAssertEqual(m.dayCount, 31)
    }
}
