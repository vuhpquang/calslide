import XCTest
@testable import CalSlideCore

final class WorkingTimeTests: XCTestCase {
    func testStandardIsMondayToFridayNineToSix() {
        XCTAssertEqual(WorkingTime.standard.days, [2, 3, 4, 5, 6])
        XCTAssertEqual(WorkingTime.standard.start, 540)
        XCTAssertEqual(WorkingTime.standard.end, 1080)
        XCTAssertTrue(WorkingTime.standard.isWorkDay(weekday: 2))
        XCTAssertFalse(WorkingTime.standard.isWorkDay(weekday: 1))
        XCTAssertFalse(WorkingTime.standard.isWorkDay(weekday: 7))
    }

    func testSanitizedKeepsValidValues() {
        let w = WorkingTime.sanitized(days: [1, 2], start: 480, end: 1020)
        XCTAssertEqual(w, WorkingTime(days: [1, 2], start: 480, end: 1020))
    }

    func testSanitizedFallsBackWhenEndNotAfterStart() {
        XCTAssertEqual(WorkingTime.sanitized(days: [2], start: 600, end: 600).start, WorkingTime.standard.start)
        XCTAssertEqual(WorkingTime.sanitized(days: [2], start: 600, end: 540).end, WorkingTime.standard.end)
    }

    func testSanitizedFallsBackWhenOutOfRange() {
        XCTAssertEqual(WorkingTime.sanitized(days: [2], start: -30, end: 600).start, 540)
        XCTAssertEqual(WorkingTime.sanitized(days: [2], start: 540, end: 1500).end, 1080)
    }

    func testSanitizedRoundsDownToThirtyMinutes() {
        let w = WorkingTime.sanitized(days: [2], start: 545, end: 1099)
        XCTAssertEqual(w.start, 540)
        XCTAssertEqual(w.end, 1080)
    }

    func testSanitizedRequiresThirtyMinutesAfterRounding() {
        // 541…569 both round to 540…540: not a valid range.
        XCTAssertEqual(WorkingTime.sanitized(days: [2], start: 541, end: 569), WorkingTime(days: [2], start: 540, end: 1080))
    }

    func testEmptyDaysAreKept() {
        XCTAssertTrue(WorkingTime.sanitized(days: [], start: 540, end: 1080).days.isEmpty)
    }

    func testSanitizedDropsInvalidWeekdays() {
        XCTAssertEqual(WorkingTime.sanitized(days: [0, 2, 8], start: 540, end: 1080).days, [2])
    }

    func testOffHourRangesClippedToVisibleHours() {
        let w = WorkingTime.standard
        XCTAssertEqual(w.offHourRanges(visible: HourRange(start: 7, end: 22)), [420..<540, 1080..<1320])
    }

    func testOffHourRangesFullDay() {
        XCTAssertEqual(WorkingTime.standard.offHourRanges(visible: .all), [0..<540, 1080..<1440])
    }

    func testOffHourRangesWhenVisibleInsideWork() {
        XCTAssertEqual(WorkingTime.standard.offHourRanges(visible: HourRange(start: 10, end: 16)), [])
    }

    func testOffHourRangesWhenVisibleEntirelyOutsideWork() {
        XCTAssertEqual(WorkingTime.standard.offHourRanges(visible: HourRange(start: 19, end: 23)), [1140..<1380])
    }

    func testOffHourRangesOnlyBefore() {
        XCTAssertEqual(WorkingTime.standard.offHourRanges(visible: HourRange(start: 6, end: 12)), [360..<540])
    }
}
