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
        Theme.setAccent(.teal)  // Prefs set the app-wide accent; leave it as other tests expect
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
        // Owner additions (spec goals 14–17).
        XCTAssertTrue(prefs.todayBorder)
        XCTAssertTrue(prefs.todayBackground)
        XCTAssertTrue(prefs.todayBadge)
        XCTAssertEqual(prefs.accent, "teal")
        XCTAssertEqual(prefs.firstWeekday, 0, "0 = the system's first day of the week")
        XCTAssertEqual(prefs.timeFormat, .system)
        XCTAssertTrue(prefs.shadeWeekends)
        XCTAssertTrue(prefs.showOverview)
        XCTAssertEqual(prefs.launchShows, .lastPlace)
    }

    func testRoundTripOwnerAdditions() {
        let prefs = Prefs(defaults: defaults, reduceMotion: false)
        prefs.todayBorder = false
        prefs.todayBackground = false
        prefs.todayBadge = false
        prefs.accent = "custom:#1E90FF"
        prefs.firstWeekday = 2
        prefs.timeFormat = .h24
        prefs.shadeWeekends = false
        prefs.showOverview = false
        prefs.launchShows = .thisMonth

        for key in ["calslide.today.border", "calslide.today.background", "calslide.today.badge", "calslide.accent",
                    "calslide.firstWeekday", "calslide.timeFormat", "calslide.shadeWeekends",
                    "calslide.showOverview", "calslide.launchShows"] {
            XCTAssertNotNil(defaults.object(forKey: key), key)
        }
        XCTAssertEqual(defaults.string(forKey: "calslide.accent"), "custom:#1E90FF")
        XCTAssertEqual(defaults.string(forKey: "calslide.timeFormat"), "h24")
        XCTAssertEqual(defaults.string(forKey: "calslide.launchShows"), "thisMonth")
        XCTAssertEqual(defaults.integer(forKey: "calslide.firstWeekday"), 2)

        let again = Prefs(defaults: defaults, reduceMotion: false)
        XCTAssertFalse(again.todayBorder)
        XCTAssertFalse(again.todayBackground)
        XCTAssertFalse(again.todayBadge)
        XCTAssertEqual(again.accent, "custom:#1E90FF")
        XCTAssertEqual(again.firstWeekday, 2)
        XCTAssertEqual(again.timeFormat, .h24)
        XCTAssertFalse(again.shadeWeekends)
        XCTAssertFalse(again.showOverview)
        XCTAssertEqual(again.launchShows, .thisMonth)
    }

    func testUnknownStoredValuesFallBackToDefaults() {
        defaults.set("plaid", forKey: "calslide.timeFormat")
        defaults.set("tomorrow", forKey: "calslide.launchShows")
        defaults.set(5, forKey: "calslide.firstWeekday")  // Thursday isn't offered
        let prefs = Prefs(defaults: defaults, reduceMotion: false)
        XCTAssertEqual(prefs.timeFormat, .system)
        XCTAssertEqual(prefs.launchShows, .lastPlace)
        XCTAssertEqual(prefs.firstWeekday, 0)
    }

    func testLaunchShowsThisMonthIgnoresTheSavedSpan() {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = TimeZone(identifier: "Asia/Ho_Chi_Minh")!
        let indexer = DayIndexer(calendar: cal)
        let today = cal.date(from: DateComponents(year: 2026, month: 12, day: 9, hour: 10))!
        let dec1 = indexer.index(of: cal.date(from: DateComponents(year: 2026, month: 12, day: 1))!)
        let prefs = Prefs(defaults: defaults, reduceMotion: false)
        prefs.span = TimeSpan(start: 10, dayCount: 7)
        prefs.launchShows = .thisMonth
        XCTAssertEqual(prefs.initialSpan(indexer: indexer, today: today), TimeSpan(start: Double(dec1), dayCount: 31))
        prefs.launchShows = .lastPlace
        XCTAssertEqual(prefs.initialSpan(indexer: indexer, today: today), TimeSpan(start: 10, dayCount: 7))
    }

    func testFirstWeekdayFollowsTheSystemUntilChosen() {
        let prefs = Prefs(defaults: defaults, reduceMotion: false)
        XCTAssertEqual(prefs.effectiveFirstWeekday(system: 2), 2)
        prefs.firstWeekday = 1
        XCTAssertEqual(prefs.effectiveFirstWeekday(system: 2), 1)
        prefs.firstWeekday = 7
        XCTAssertEqual(prefs.effectiveFirstWeekday(system: 1), 7)
    }

    func testTimeFormatFormatsHours() {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = TimeZone(identifier: "UTC")!
        cal.locale = Locale(identifier: "en_US")
        let date = cal.date(from: DateComponents(year: 2026, month: 12, day: 9, hour: 14, minute: 5))!
        XCTAssertEqual(TimeFormat.h24.formatter(calendar: cal).string(from: date), "14:05")
        let twelve = TimeFormat.h12.formatter(calendar: cal).string(from: date)
        XCTAssertTrue(twelve.hasPrefix("2:05"), twelve)
        XCTAssertTrue(twelve.hasSuffix("PM"), twelve)
        cal.locale = Locale(identifier: "en_GB")
        XCTAssertTrue(TimeFormat.h12.formatter(calendar: cal).string(from: date).hasPrefix("2:05"))
        XCTAssertEqual(HourLabel.text(14, format: .h24, calendar: cal), "14:00")
    }

    func testAppearanceAndWorkingTimeDefaults() {
        let prefs = Prefs(defaults: defaults, reduceMotion: false)
        XCTAssertEqual(prefs.appearance, .system)
        XCTAssertEqual(prefs.workDays, [2, 3, 4, 5, 6])
        XCTAssertEqual(prefs.workStart, 540)
        XCTAssertEqual(prefs.workEnd, 1080)
        XCTAssertTrue(prefs.shadeOffHours)
        XCTAssertEqual(prefs.workingTime, .standard)
        XCTAssertEqual(AppearanceMode.allCases.map(\.rawValue), ["system", "light", "dark"])
    }

    func testAppearanceAndWorkingTimeRoundTrip() {
        let prefs = Prefs(defaults: defaults, reduceMotion: false)
        prefs.appearance = .dark
        prefs.workDays = [1, 2, 3]
        prefs.workStart = 480
        prefs.workEnd = 1020
        prefs.shadeOffHours = false
        XCTAssertEqual(defaults.string(forKey: "calslide.appearance"), "dark")
        XCTAssertEqual(defaults.array(forKey: "calslide.workDays") as? [Int], [1, 2, 3])
        XCTAssertEqual(defaults.integer(forKey: "calslide.workStart"), 480)
        XCTAssertEqual(defaults.integer(forKey: "calslide.workEnd"), 1020)
        XCTAssertEqual(defaults.object(forKey: "calslide.shadeOffHours") as? Bool, false)
        let again = Prefs(defaults: defaults, reduceMotion: false)
        XCTAssertEqual(again.appearance, .dark)
        XCTAssertEqual(again.workDays, [1, 2, 3])
        XCTAssertEqual(again.workStart, 480)
        XCTAssertEqual(again.workEnd, 1020)
        XCTAssertFalse(again.shadeOffHours)
    }

    func testEmptyWorkDaysSurvive() {
        let prefs = Prefs(defaults: defaults, reduceMotion: false)
        prefs.workDays = []
        XCTAssertEqual(Prefs(defaults: defaults, reduceMotion: false).workDays, [])
    }

    func testInvalidStoredWorkingTimeFallsBack() {
        defaults.set("sepia", forKey: "calslide.appearance")
        defaults.set(900, forKey: "calslide.workStart")
        defaults.set(600, forKey: "calslide.workEnd")  // end before start
        let prefs = Prefs(defaults: defaults, reduceMotion: false)
        XCTAssertEqual(prefs.appearance, .system)
        XCTAssertEqual(prefs.workStart, 540)
        XCTAssertEqual(prefs.workEnd, 1080)
    }

    func testSettingWorkingTimeRangeKeepsItValid() {
        let prefs = Prefs(defaults: defaults, reduceMotion: false)
        prefs.workingTime = WorkingTime(days: [2], start: 700, end: 700)  // invalid: falls back
        XCTAssertEqual(prefs.workStart, 540)
        XCTAssertEqual(prefs.workEnd, 1080)
        XCTAssertEqual(prefs.workDays, [2])
    }

    func testSettingsPaneKeyIsStable() {
        XCTAssertEqual(Prefs.Key.settingsPane, "calslide.settings.pane")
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

    // MARK: Highlights (0.3.0)

    private func highlight(_ label: String, _ from: String, _ to: String, _ color: HighlightColor = .blue) -> Highlight {
        Highlight(label: label, color: color, start: CalendarDate(string: from)!, end: CalendarDate(string: to)!)
    }

    func testHighlightsDefaultToNoneAndSurviveARelaunch() {
        let prefs = Prefs(defaults: defaults, reduceMotion: false)
        XCTAssertTrue(prefs.highlights.isEmpty)
        let a = highlight("Trip", "2026-12-24", "2026-12-28", .teal)
        let b = highlight("Birthday", "2026-12-09", "2026-12-09", .pink)
        prefs.addHighlight(a)
        prefs.addHighlight(b)
        XCTAssertEqual(Prefs(defaults: defaults, reduceMotion: false).highlights, [a, b], "creation order is kept")
        // The stored value is the JSON file format under its own key.
        let text = String(decoding: defaults.data(forKey: "calslide.highlights") ?? Data(), as: UTF8.self)
        XCTAssertTrue(text.contains("\"2026-12-24\"") && text.contains("\"teal\""))
    }

    func testUpdateAndRemoveHighlight() {
        let prefs = Prefs(defaults: defaults, reduceMotion: false)
        var a = highlight("Trip", "2026-12-24", "2026-12-28")
        prefs.addHighlight(a)
        a.label = "Holiday"
        prefs.updateHighlight(a)
        XCTAssertEqual(prefs.highlights.map(\.label), ["Holiday"])
        prefs.updateHighlight(highlight("Ghost", "2026-01-01", "2026-01-01"))  // unknown id: ignored
        XCTAssertEqual(prefs.highlights.count, 1)
        prefs.removeHighlight(id: a.id)
        XCTAssertTrue(prefs.highlights.isEmpty)
        XCTAssertTrue(Prefs(defaults: defaults, reduceMotion: false).highlights.isEmpty)
    }

    func testHighlightsAreSanitizedOnTheWayIn() {
        let prefs = Prefs(defaults: defaults, reduceMotion: false)
        prefs.addHighlight(highlight(" x ", "2026-12-10", "2026-12-01"))
        XCTAssertEqual(prefs.highlights.first?.label, "x")
        XCTAssertEqual(prefs.highlights.first?.start, CalendarDate(string: "2026-12-01"))
    }

    func testGarbageHighlightsReadAsNone() {
        defaults.set(Data("not json".utf8), forKey: "calslide.highlights")
        XCTAssertTrue(Prefs(defaults: defaults, reduceMotion: false).highlights.isEmpty)
    }
}
