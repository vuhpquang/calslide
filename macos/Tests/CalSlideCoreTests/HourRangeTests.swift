import XCTest
@testable import CalSlideCore

/// The time-slot hour range: From < To, both inside 0…24.
final class HourRangeTests: XCTestCase {
    func testDefaultIsTheWholeDay() {
        XCTAssertEqual(HourRange.all, HourRange(start: 0, end: 24))
    }

    func testStartOptionsLeaveFourHoursBeforeTheEnd() {
        XCTAssertEqual(HourRange(start: 8, end: 20).startOptions, Array(0...16))
        XCTAssertEqual(HourRange(start: 0, end: 4).startOptions, [0])
    }

    func testEndOptionsStartFourHoursAfterTheStart() {
        XCTAssertEqual(HourRange(start: 8, end: 20).endOptions, Array(12...24))
        XCTAssertEqual(HourRange(start: 20, end: 24).endOptions, [24])
    }

    func testSettingTheStartPastTheEndPushesTheEnd() {
        XCTAssertEqual(HourRange(start: 8, end: 12).withStart(12), HourRange(start: 12, end: 16))
        XCTAssertEqual(HourRange(start: 8, end: 12).withStart(30), HourRange(start: 20, end: 24))
        XCTAssertEqual(HourRange(start: 8, end: 12).withStart(-3), HourRange(start: 0, end: 12))
    }

    func testSettingTheEndBeforeTheStartPullsTheStart() {
        XCTAssertEqual(HourRange(start: 8, end: 12).withEnd(8), HourRange(start: 4, end: 8))
        XCTAssertEqual(HourRange(start: 8, end: 12).withEnd(0), HourRange(start: 0, end: 4))
        XCTAssertEqual(HourRange(start: 8, end: 12).withEnd(99), HourRange(start: 8, end: 24))
    }

    func testSettingsCantMakeARangeShorterThanFourHours() {
        let ranges = (0...24).flatMap { s in (0...24).map { e in HourRange.sanitized(start: s, end: e) } }
        for range in ranges {
            for option in range.startOptions {
                XCTAssertGreaterThanOrEqual(range.end - option, HourRange.minimumHours)
                let r = range.withStart(option)
                XCTAssertGreaterThanOrEqual(r.end - r.start, HourRange.minimumHours, "\(range) from \(option)")
            }
            for option in range.endOptions {
                XCTAssertGreaterThanOrEqual(option - range.start, HourRange.minimumHours)
                let r = range.withEnd(option)
                XCTAssertGreaterThanOrEqual(r.end - r.start, HourRange.minimumHours, "\(range) to \(option)")
            }
            for hour in -2...26 {
                XCTAssertGreaterThanOrEqual(range.withStart(hour).end - range.withStart(hour).start, 4)
                XCTAssertGreaterThanOrEqual(range.withEnd(hour).end - range.withEnd(hour).start, 4)
            }
        }
    }

    func testSanitizedRepairsStoredNonsense() {
        XCTAssertEqual(HourRange.sanitized(start: 10, end: 10), HourRange(start: 10, end: 14))
        XCTAssertEqual(HourRange.sanitized(start: 20, end: 5), HourRange(start: 20, end: 24))
        XCTAssertEqual(HourRange.sanitized(start: -1, end: 40), HourRange(start: 0, end: 24))
        XCTAssertEqual(HourRange.sanitized(start: 24, end: 24), HourRange(start: 20, end: 24))
        XCTAssertEqual(HourRange.sanitized(start: 10, end: 12), HourRange(start: 10, end: 14), "grows to 4 h")
        XCTAssertEqual(HourRange.sanitized(start: 22, end: 23), HourRange(start: 20, end: 24))
        XCTAssertEqual(HourRange.sanitized(start: 7, end: 19), HourRange(start: 7, end: 19))
    }

    func testNudgingAShortRangeMayAlwaysWidenIt() {
        // Only an unsanitized value can be this short, but the menu must never be stuck on one.
        let short = HourRange(start: 10, end: 12)
        XCTAssertTrue(short.canNudge(.start, by: -1))
        XCTAssertTrue(short.canNudge(.end, by: 1))
        XCTAssertFalse(short.canNudge(.start, by: 1))
        XCTAssertFalse(short.canNudge(.end, by: -1))
        XCTAssertEqual(short.nudged(.start, by: -1), HourRange(start: 9, end: 12))
    }
}
