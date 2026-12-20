import Foundation
import XCTest
@testable import CalSlide

/// Usage analytics: stable, valid feature ids, and each id at most once per 10 minutes.
final class UsageTests: XCTestCase {
    func testFeatureIdsAreSnakeCaseAndValidEventValues() throws {
        let pattern = try NSRegularExpression(pattern: "^[a-z][a-z0-9_]{1,47}$")
        for feature in UsageFeature.allCases {
            let id = feature.rawValue
            XCTAssertNotNil(pattern.firstMatch(in: id, range: NSRange(id.startIndex..., in: id)), id)
        }
        XCTAssertEqual(Set(UsageFeature.allCases.map(\.rawValue)).count, UsageFeature.allCases.count)
    }

    /// The ids are what the dashboards group by: renaming one splits its history.
    func testFeatureIdsDoNotChange() {
        XCTAssertEqual(UsageFeature.allCases.map(\.rawValue), [
            "day_opened", "page_navigation", "zoom", "today", "year_band", "view_timeline", "view_tiles",
            "interaction_mode", "calendar_filter", "event_details", "day_summary", "highlight_editor",
            "settings", "about",
        ])
    }

    func testThrottleAllowsEachFeatureOncePerTenMinutes() {
        var throttle = FeatureThrottle()
        let start = Date(timeIntervalSinceReferenceDate: 1_000_000)
        XCTAssertTrue(throttle.allows(.zoom, at: start))
        XCTAssertFalse(throttle.allows(.zoom, at: start.addingTimeInterval(1)))
        XCTAssertFalse(throttle.allows(.zoom, at: start.addingTimeInterval(599)))
        XCTAssertTrue(throttle.allows(.today, at: start.addingTimeInterval(1)), "other ids are independent")
        XCTAssertTrue(throttle.allows(.zoom, at: start.addingTimeInterval(600)))
        XCTAssertFalse(throttle.allows(.zoom, at: start.addingTimeInterval(601)))
    }
}
