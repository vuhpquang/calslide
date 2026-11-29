import CalSlideCore
import Foundation
import XCTest
@testable import CalSlide

@MainActor
final class PrefsTests: XCTestCase {
    private var suiteName = ""
    private var defaults: UserDefaults!

    override func setUp() async throws {
        suiteName = "calslide.tests.prefs.\(UUID().uuidString)"
        defaults = UserDefaults(suiteName: suiteName)
    }

    override func tearDown() async throws {
        defaults.removePersistentDomain(forName: suiteName)
        defaults = nil
    }

    func testDefaults() {
        let prefs = Prefs(defaults: defaults, reduceMotion: false)
        XCTAssertEqual(prefs.view, .timeline)
        XCTAssertEqual(prefs.interaction, .slide)
        XCTAssertFalse(prefs.interactionChosen)
        XCTAssertFalse(prefs.timeSlots, "direction C: days stacked by default")
        XCTAssertNil(prefs.span)
        XCTAssertEqual(prefs.hiddenCalendars, [])
        XCTAssertEqual(prefs.hourStart, 0)
        XCTAssertEqual(prefs.hourEnd, 24)
        XCTAssertFalse(prefs.weekNumbers)
        XCTAssertFalse(prefs.sidebarVisible, "DESIGN.md: sidebar hidden by default")
    }

    func testRoundTripAllKeys() {
        let prefs = Prefs(defaults: defaults, reduceMotion: false)
        prefs.view = .tiles
        prefs.interaction = .click
        prefs.timeSlots = true
        prefs.span = TimeSpan(start: 9_100.5, dayCount: 14)
        prefs.hiddenCalendars = ["work", "holidays"]
        prefs.hourStart = 7
        prefs.hourEnd = 21
        prefs.weekNumbers = true
        prefs.sidebarVisible = true

        // The keys are a file format: never renamed.
        for key in ["calslide.view", "calslide.interaction", "calslide.interactionChosen", "calslide.timeSlots",
                    "calslide.span", "calslide.hiddenCalendars", "calslide.hourStart", "calslide.hourEnd",
                    "calslide.weekNumbers", "calslide.sidebarVisible"] {
            XCTAssertNotNil(defaults.object(forKey: key), key)
        }
        XCTAssertEqual(defaults.string(forKey: "calslide.view"), "tiles")
        XCTAssertEqual(defaults.string(forKey: "calslide.interaction"), "click")

        let again = Prefs(defaults: defaults, reduceMotion: false)
        XCTAssertEqual(again.view, .tiles)
        XCTAssertEqual(again.interaction, .click)
        XCTAssertTrue(again.interactionChosen)
        XCTAssertTrue(again.timeSlots)
        XCTAssertEqual(again.span, TimeSpan(start: 9_100.5, dayCount: 14))
        XCTAssertEqual(again.hiddenCalendars, ["work", "holidays"])
        XCTAssertEqual(again.hourStart, 7)
        XCTAssertEqual(again.hourEnd, 21)
        XCTAssertTrue(again.weekNumbers)
        XCTAssertTrue(again.sidebarVisible)

        again.span = nil
        XCTAssertNil(Prefs(defaults: defaults, reduceMotion: false).span)
    }

    func testReduceMotionDefaultsToClickOnlyWhenNotChosen() {
        XCTAssertEqual(Prefs(defaults: defaults, reduceMotion: true).interaction, .click)
        XCTAssertEqual(Prefs(defaults: defaults, reduceMotion: false).interaction, .slide)

        let chosen = Prefs(defaults: defaults, reduceMotion: true)
        chosen.interaction = .slide  // the user picked Slide with Reduce Motion on
        XCTAssertTrue(chosen.interactionChosen)
        XCTAssertEqual(Prefs(defaults: defaults, reduceMotion: true).interaction, .slide)
    }

    func testInitialSpanIsMonthContainingToday() {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = TimeZone(identifier: "Asia/Ho_Chi_Minh")!
        let indexer = DayIndexer(calendar: cal)
        let today = cal.date(from: DateComponents(year: 2026, month: 12, day: 9, hour: 10))!
        let prefs = Prefs(defaults: defaults, reduceMotion: false)
        let dec1 = indexer.index(of: cal.date(from: DateComponents(year: 2026, month: 12, day: 1))!)
        XCTAssertEqual(prefs.initialSpan(indexer: indexer, today: today), TimeSpan(start: Double(dec1), dayCount: 31))
        prefs.span = TimeSpan(start: 10, dayCount: 7)
        XCTAssertEqual(prefs.initialSpan(indexer: indexer, today: today), TimeSpan(start: 10, dayCount: 7))
    }
}
