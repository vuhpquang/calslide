import CalSlideCore
import Foundation
import XCTest

/// The expected links are what `-[EKEvent showEventURLString]` printed for unsaved events on macOS 27.3 in
/// Asia/Ho_Chi_Minh (start 2026-12-23 04:26:40 UTC).
final class CalendarAppLinkTests: XCTestCase {
    private let id = "0BC91B46-6268-4630-A86B-3B940C45D216"
    private let start = Date(timeIntervalSince1970: 1_798_000_000)
    private let local = TimeZone(identifier: "Asia/Ho_Chi_Minh")!

    private func link(_ occurrence: Date?, _ zone: TimeZone?) -> String? {
        CalendarAppLink.url(itemID: id, occurrence: occurrence, timeZone: zone, localTimeZone: local,
                            host: "occurrence")?.absoluteString
    }

    func testASingleEventIsItsIdentifier() {
        XCTAssertEqual(link(nil, local), "ical://occurrence/\(id)?method=show&options=more")
    }

    func testARepeatingEventNamesItsOccurrenceInUTC() {
        XCTAssertEqual(link(start, TimeZone(identifier: "Asia/Tokyo")),
                       "ical://occurrence/20261223T042640Z/\(id)?method=show&options=more")
    }

    func testAFloatingEventNamesItsWallClock() {
        XCTAssertEqual(link(start, nil), "ical://occurrence/20261223T112640Z/\(id)?method=show&options=more")
    }

    func testAnAllDayEventNamesItsDate() {
        let midnight = Date(timeIntervalSince1970: 1_797_958_800)  // 2026-12-22 17:00 UTC = Dec 23, 00:00 local
        XCTAssertEqual(link(midnight, nil), "ical://occurrence/20261223T000000Z/\(id)?method=show&options=more")
    }

    func testAnIdentifierIsEscapedAndAnEmptyOneHasNoLink() {
        XCTAssertEqual(CalendarAppLink.url(itemID: "a/b:c?", occurrence: nil, timeZone: nil, host: "occurrence")?.absoluteString,
                       "ical://occurrence/a%2Fb%3Ac%3F?method=show&options=more")
        XCTAssertNil(CalendarAppLink.url(itemID: "", occurrence: nil, timeZone: nil))
    }
}
