import XCTest
@testable import CalSlideCore

/// The time-slot hour range: From < To, both inside 0…24.
final class HourRangeTests: XCTestCase {
    func testDefaultIsTheWholeDay() {
        XCTAssertEqual(HourRange.all, HourRange(start: 0, end: 24))
    }

    func testStartOptionsStopBeforeTheEnd() {
        XCTAssertEqual(HourRange(start: 8, end: 20).startOptions, Array(0...19))
        XCTAssertEqual(HourRange(start: 0, end: 1).startOptions, [0])
    }

    func testEndOptionsStartAfterTheStart() {
        XCTAssertEqual(HourRange(start: 8, end: 20).endOptions, Array(9...24))
        XCTAssertEqual(HourRange(start: 23, end: 24).endOptions, [24])
    }

    func testSettingTheStartPastTheEndPushesTheEnd() {
        XCTAssertEqual(HourRange(start: 8, end: 12).withStart(12), HourRange(start: 12, end: 13))
        XCTAssertEqual(HourRange(start: 8, end: 12).withStart(30), HourRange(start: 23, end: 24))
        XCTAssertEqual(HourRange(start: 8, end: 12).withStart(-3), HourRange(start: 0, end: 12))
    }

    func testSettingTheEndBeforeTheStartPullsTheStart() {
        XCTAssertEqual(HourRange(start: 8, end: 12).withEnd(8), HourRange(start: 7, end: 8))
        XCTAssertEqual(HourRange(start: 8, end: 12).withEnd(0), HourRange(start: 0, end: 1))
        XCTAssertEqual(HourRange(start: 8, end: 12).withEnd(99), HourRange(start: 8, end: 24))
    }

    func testSanitizedRepairsStoredNonsense() {
        XCTAssertEqual(HourRange.sanitized(start: 10, end: 10), HourRange(start: 10, end: 11))
        XCTAssertEqual(HourRange.sanitized(start: 20, end: 5), HourRange(start: 20, end: 21))
        XCTAssertEqual(HourRange.sanitized(start: -1, end: 40), HourRange(start: 0, end: 24))
        XCTAssertEqual(HourRange.sanitized(start: 24, end: 24), HourRange(start: 23, end: 24))
    }
}
