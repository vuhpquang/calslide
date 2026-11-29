import CalSlideCore
import Foundation
import XCTest
@testable import CalSlide

@MainActor
final class TimelineModelTests: XCTestCase {
    private var suiteName = ""
    private var defaults: UserDefaults!
    private var prefs: Prefs!
    private let indexer: DayIndexer = {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = TimeZone(identifier: "Asia/Ho_Chi_Minh")!
        return DayIndexer(calendar: cal)
    }()

    override func setUp() async throws {
        suiteName = "calslide.tests.timeline.\(UUID().uuidString)"
        defaults = UserDefaults(suiteName: suiteName)
        prefs = Prefs(defaults: defaults, reduceMotion: false)
    }

    override func tearDown() async throws {
        defaults.removePersistentDomain(forName: suiteName)
        defaults = nil
        prefs = nil
    }

    private func date(_ y: Int, _ m: Int, _ d: Int, _ h: Int = 0, _ min: Int = 0) -> Date {
        indexer.calendar.date(from: DateComponents(year: y, month: m, day: d, hour: h, minute: min))!
    }

    private func day(_ y: Int, _ m: Int, _ d: Int) -> Int { indexer.index(of: date(y, m, d)) }

    private func makeModel(reduceMotion: Bool = false) -> TimelineModel {
        let source = StubSource(calendars: [], events: [])
        let calendars = CalendarStore(source: source, indexer: indexer, prefs: prefs)
        let now = date(2026, 12, 9, 10, 30)
        return TimelineModel(indexer: indexer, prefs: prefs, store: calendars, reduceMotion: reduceMotion,
                             clock: { now })
    }

    /// A 30-day window starting on a whole day, 1000 pt wide: 33.3 pt per day, x 500 = day 9015.
    private func evenModel(reduceMotion: Bool = false) -> TimelineModel {
        let model = makeModel(reduceMotion: reduceMotion)
        model.span = TimeSpan(start: 9000, dayCount: 30)
        model.width = 1000
        return model
    }

    func testStartsOnTodaysMonth() {
        let model = makeModel()
        XCTAssertEqual(model.span, TimeSpan(start: Double(day(2026, 12, 1)), dayCount: 31))
        XCTAssertEqual(model.today, day(2026, 12, 9))
        XCTAssertEqual(model.progress, 0)
        XCTAssertNil(model.focus)
    }

    func testOverviewClickCentersSpan() {
        let model = makeModel()
        let count = model.span.dayCount
        model.overviewSelect(fraction: 0.5, year: 2026)
        XCTAssertEqual(model.span.dayCount, count)
        XCTAssertEqual(model.span.start + model.span.dayCount / 2, Double(day(2026, 7, 2)) + 0.5, accuracy: 1e-9)
    }

    func testOverviewClickStaysInsideTheYear() {
        let model = makeModel()
        model.overviewSelect(fraction: 1.4, year: 2026)
        let middle = Int((model.span.start + model.span.dayCount / 2).rounded(.down))
        XCTAssertEqual(middle, day(2026, 12, 31))
    }

    func testVerticalScrollZoomsAtPointer() {
        let model = evenModel()
        let before = model.span
        let underPointer = before.start + 0.25 * before.dayCount
        model.scroll(dx: 0, dy: -10, at: 250, width: 1000, precise: true)
        XCTAssertLessThan(model.span.dayCount, before.dayCount)
        XCTAssertEqual(model.span.start + 0.25 * model.span.dayCount, underPointer, accuracy: 1e-9)
    }

    func testHorizontalScrollPans() {
        let model = evenModel()
        model.scroll(dx: 50, dy: 0, at: 500, width: 1000, precise: true)
        XCTAssertEqual(model.span.start, 9001.5, accuracy: 1e-9)
        XCTAssertEqual(model.span.dayCount, 30)
    }

    func testShiftWheelPans() {
        let model = evenModel()
        model.scroll(dx: 0, dy: 1, at: 500, width: 1000, precise: false, shift: true)
        XCTAssertEqual(model.span.dayCount, 30, "Shift+wheel must not zoom")
        XCTAssertGreaterThan(model.span.start, 9000)
    }

    func testPinchZoomsInAtPointer() {
        let model = evenModel()
        let underPointer = 9000 + 0.75 * 30.0
        model.magnify(0.2, at: 750, width: 1000)
        XCTAssertLessThan(model.span.dayCount, 30)
        XCTAssertEqual(model.span.start + 0.75 * model.span.dayCount, underPointer, accuracy: 1e-9)
    }

    func testSlideHoverGlidesOpenAndCloses() {
        let model = evenModel()
        model.hover(x: 500, width: 1000)
        XCTAssertEqual(model.hoverDay, 9015.5)
        XCTAssertEqual(model.focus, 9015.5, "focus snaps to the hovered day's centre")
        XCTAssertEqual(model.progress, 0)
        XCTAssertTrue(model.isAnimating)
        for _ in 0..<12 { _ = model.step(dt: 1.0 / 120) }  // 0.1 s of display-link frames
        XCTAssertGreaterThan(model.progress, 0.5)
        for _ in 0..<30 { _ = model.step(dt: 1.0 / 120) }
        XCTAssertEqual(model.progress, 1)
        XCTAssertFalse(model.isAnimating)
        XCTAssertEqual(model.cardDay, 9015)

        model.hover(x: nil, width: 1000)
        XCTAssertNil(model.hoverDay)
        for _ in 0..<60 { _ = model.step(dt: 1.0 / 120) }
        XCTAssertEqual(model.progress, 0)
        XCTAssertNil(model.focus, "a closed slide forgets its focus")
        XCTAssertFalse(model.isAnimating)
    }

    func testClickModeHoverDoesNotMoveColumns() {
        prefs.interaction = .click
        let model = evenModel()
        model.hover(x: 500, width: 1000)
        _ = model.step(dt: 0.5)
        XCTAssertEqual(model.progress, 0)
        XCTAssertNil(model.focus)
        XCTAssertEqual(model.hoverCardDay, 9015)
        model.hover(x: nil, width: 1000)
        XCTAssertNil(model.hoverCardDay)
    }

    func testClickTogglesOpenDay() {
        prefs.interaction = .click
        let model = evenModel()
        XCTAssertEqual(model.click(x: 500, y: 300), .toggledDay(9015))
        XCTAssertEqual(model.openDay, 9015)
        XCTAssertEqual(model.progress, 1)
        XCTAssertEqual(model.cardDay, 9015)
        XCTAssertNil(model.hoverCardDay, "the open day shows its own agenda, not a hover card")
        XCTAssertEqual(model.click(x: 500, y: 300), .toggledDay(9015))
        XCTAssertNil(model.openDay)
        XCTAssertEqual(model.progress, 0)
    }

    func testClickOnEventSelectsIt() {
        let model = evenModel()
        model.hitRegions = [HitRegion(rect: CGRect(x: 490, y: 100, width: 30, height: 20), eventID: "e1")]
        XCTAssertEqual(model.click(x: 500, y: 110), .event("e1"))
        XCTAssertEqual(model.selectedEventID, "e1")
        XCTAssertEqual(model.click(x: 500, y: 300), .none, "Slide: an empty click only closes the details")
        XCTAssertNil(model.selectedEventID)
    }

    func testEscapeClosesPopoverThenDay() {
        prefs.interaction = .click
        let model = evenModel()
        _ = model.click(x: 500, y: 300)
        model.hitRegions = [HitRegion(rect: CGRect(x: 490, y: 100, width: 30, height: 20), eventID: "e1")]
        XCTAssertEqual(model.click(x: 500, y: 110), .event("e1"))
        XCTAssertEqual(model.openDay, 9015)
        model.key(.escape)
        XCTAssertNil(model.selectedEventID)
        XCTAssertEqual(model.openDay, 9015)
        model.key(.escape)
        XCTAssertNil(model.openDay)
    }

    func testReduceMotionJumpsProgress() {
        let model = evenModel(reduceMotion: true)
        model.hover(x: 500, width: 1000)
        XCTAssertEqual(model.progress, 1)
        XCTAssertEqual(model.focus, 9015.5)
        XCTAssertFalse(model.isAnimating)
        model.hover(x: nil, width: 1000)
        XCTAssertEqual(model.progress, 0)
        XCTAssertNil(model.focus)
    }

    func testKeysPageZoomAndToday() {
        let model = evenModel()
        model.key(.right)
        XCTAssertEqual(model.span.start, 9030)
        model.key(.left)
        model.key(.left)
        XCTAssertEqual(model.span.start, 8970)
        model.key(.zoomIn)
        XCTAssertLessThan(model.span.dayCount, 30)
        model.key(.zoomOut)
        model.key(.zoomOut)
        XCTAssertGreaterThan(model.span.dayCount, 30)
        model.key(.today)
        XCTAssertTrue(model.span.start <= Double(model.today) && Double(model.today) < model.span.end)
    }

    func testSwitchingInteractionResetsTheSlide() {
        let model = evenModel(reduceMotion: true)
        model.hover(x: 500, width: 1000)
        model.setInteraction(.click)
        XCTAssertEqual(prefs.interaction, .click)
        XCTAssertEqual(model.progress, 0)
        XCTAssertNil(model.focus)
        XCTAssertNil(model.openDay)
    }

    func testTitleNamesTheMonthOrYear() {
        let model = makeModel()
        XCTAssertTrue(model.title.contains("2026"))
        model.span = TimeSpan(start: Double(day(2026, 1, 1)), dayCount: 366)
        XCTAssertFalse(model.title.contains("December"))
    }

    // MARK: Fix round 1

    /// Opens day 9008 in Slide and returns a pointer x well inside its (warped) column, far from where the
    /// linear layout would put that date.
    private func openSlide(_ model: TimelineModel) -> Double {
        model.hover(x: 280, width: 1000)
        for _ in 0..<60 { _ = model.step(dt: 1.0 / 120) }
        let column = model.columns(width: 1000).first { $0.day == 9008 }!
        return column.x + column.width * 0.75
    }

    func testSlideZoomKeepsTheOpenDayUnderThePointer() {
        let model = evenModel()
        let x = openSlide(model)
        XCTAssertEqual(model.day(at: x, width: 1000), 9008)
        model.scroll(dx: 0, dy: -1000, at: x, width: 1000, precise: true)
        XCTAssertEqual(model.span.dayCount, 7, "zoomed all the way in")
        XCTAssertEqual(model.day(at: x, width: 1000), 9008, "zoom in moved the open day")
        model.scroll(dx: 0, dy: 1200, at: x, width: 1000, precise: true)
        XCTAssertGreaterThan(model.span.dayCount, 120)
        XCTAssertEqual(model.day(at: x, width: 1000), 9008, "zoom out moved the open day")
        model.magnify(0.3, at: x, width: 1000)
        XCTAssertEqual(model.day(at: x, width: 1000), 9008, "pinch moved the open day")
        model.key(.zoomIn)
        XCTAssertEqual(model.day(at: x, width: 1000), 9008, "+ moved the open day")
    }

    func testClickWhileDetailsOpenOnlyClosesThem() {
        prefs.interaction = .click
        let model = evenModel()
        model.selectedEventID = "e1"
        XCTAssertEqual(model.click(x: 500, y: 300), .none)
        XCTAssertNil(model.selectedEventID)
        XCTAssertNil(model.openDay, "the click that dismisses the details must not open a day")
        XCTAssertEqual(model.click(x: 500, y: 300), .toggledDay(9015))
    }

    func testSlideFreezesWhileDetailsAreOpen() {
        let model = evenModel()
        let x = openSlide(model)
        model.hitRegions = [HitRegion(rect: CGRect(x: x - 5, y: 100, width: 10, height: 20), eventID: "e1")]
        XCTAssertEqual(model.click(x: x, y: 110), .event("e1"))
        let focus = model.focus
        model.hover(x: 900, width: 1000)  // the pointer heads for the popover over another day
        for _ in 0..<60 { _ = model.step(dt: 1.0 / 120) }
        XCTAssertEqual(model.focus, focus)
        model.hover(x: nil, width: 1000)  // or leaves the canvas for it
        for _ in 0..<60 { _ = model.step(dt: 1.0 / 120) }
        XCTAssertEqual(model.progress, 1)
        XCTAssertEqual(model.cardDay, 9008)

        model.selectedEventID = nil  // closed: the slide follows the pointer again
        model.hover(x: nil, width: 1000)
        for _ in 0..<60 { _ = model.step(dt: 1.0 / 120) }
        XCTAssertEqual(model.progress, 0)
    }

    // MARK: Details closing from the popover

    /// The popover closes itself (its close button, an outside click, Esc inside it) by clearing the selection,
    /// with no hover event following: the slide must still follow where the pointer went while it was frozen.
    func testClosingDetailsReleasesTheSlide() {
        let model = evenModel()
        let x = openSlide(model)
        model.hitRegions = [HitRegion(rect: CGRect(x: x - 5, y: 100, width: 10, height: 20), eventID: "e1")]
        XCTAssertEqual(model.click(x: x, y: 110), .event("e1"))
        model.hover(x: nil, width: 1000)  // the pointer left the canvas for the popover
        model.selectedEventID = nil  // the popover closed itself; no hover event follows
        for _ in 0..<60 { _ = model.step(dt: 1.0 / 120) }
        XCTAssertEqual(model.progress, 0, "the slide stayed frozen after the details closed")
        XCTAssertNil(model.focus)

        let y = openSlide(model)
        XCTAssertEqual(model.click(x: y, y: 110), .event("e1"))
        model.hover(x: 900, width: 1000)  // the pointer moved to another day while frozen
        let underPointer = model.day(at: 900, width: 1000)  // in the layout the release sees
        XCTAssertNotEqual(underPointer, model.cardDay)
        model.selectedEventID = nil
        for _ in 0..<60 { _ = model.step(dt: 1.0 / 120) }
        XCTAssertEqual(model.cardDay, underPointer, "the slide didn't follow the pointer")
    }
}
