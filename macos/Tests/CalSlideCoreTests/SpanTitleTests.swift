import XCTest
@testable import CalSlideCore

/// The toolbar title for the visible span: a month, a year, or the two months a short span crosses.
final class SpanTitleTests: XCTestCase {
    private let indexer: DayIndexer = {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = TimeZone(identifier: "Asia/Ho_Chi_Minh")!
        return DayIndexer(calendar: cal)
    }()
    private let locale = Locale(identifier: "en_US")

    private func day(_ y: Int, _ m: Int, _ d: Int) -> Double {
        Double(indexer.index(of: indexer.calendar.date(from: DateComponents(year: y, month: m, day: d))!))
    }

    private func title(_ span: TimeSpan, tiles: Bool = false) -> String {
        SpanTitle.make(span: span, isTiles: tiles, indexer: indexer, locale: locale)
    }

    func testMonthSpanNamesTheMonth() {
        XCTAssertEqual(title(TimeSpan(start: day(2026, 12, 1), dayCount: 31)), "December 2026")
    }

    func testYearSpanNamesTheYear() {
        XCTAssertEqual(title(TimeSpan(start: day(2026, 1, 1), dayCount: 365)), "2026")
    }

    func testLongSpanAcrossYearsNamesBothYears() {
        XCTAssertEqual(title(TimeSpan(start: day(2026, 7, 1), dayCount: 300)), "2026–2027")
    }

    func testWeekInsideOneMonthNamesTheMonth() {
        XCTAssertEqual(title(TimeSpan(start: day(2026, 12, 7), dayCount: 7)), "December 2026")
    }

    func testWeekAcrossMonthsNamesBoth() {
        XCTAssertEqual(title(TimeSpan(start: day(2026, 11, 28), dayCount: 7)), "Nov – Dec 2026")
    }

    func testWeekAcrossYearsNamesBothWithYears() {
        XCTAssertEqual(title(TimeSpan(start: day(2026, 12, 28), dayCount: 7)), "Dec 2026 – Jan 2027")
    }

    func testASliverOfTheNextMonthDoesNotCount() {
        // Dec 25.0 … Jan 1.2: only a fifth of Jan 1 shows.
        XCTAssertEqual(title(TimeSpan(start: day(2026, 12, 25), dayCount: 7.2)), "December 2026")
    }

    func testMonthZoomAcrossMonthsNamesTheMiddleMonth() {
        // 31 days from Nov 20: a month-sized span is named by its middle day, not as a range.
        XCTAssertEqual(title(TimeSpan(start: day(2026, 11, 20), dayCount: 31)), "December 2026")
    }

    func testTilesNamesTheMonthOfTheMiddleDay() {
        XCTAssertEqual(title(TimeSpan(start: day(2026, 11, 28), dayCount: 7), tiles: true), "December 2026")
        XCTAssertEqual(title(TimeSpan(start: day(2026, 1, 1), dayCount: 365), tiles: true), "July 2026")
    }
}
