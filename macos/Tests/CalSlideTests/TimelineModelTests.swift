import AppKit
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

    // MARK: Hour gutter (time slots)

    func testTimeSlotsGiveTheHoursAColumnBeforeTheDays() {
        let model = evenModel()
        XCTAssertEqual(model.gutter, 0)
        XCTAssertEqual(model.columns(width: 1000).first?.x, 0)
        prefs.timeSlots = true
        let gutter = Double(Theme.Size.hourGutter)
        XCTAssertEqual(model.gutter, gutter)
        let columns = model.columns(width: 1000)
        XCTAssertEqual(columns.first?.x, gutter)
        XCTAssertEqual(columns.last.map { $0.x + $0.width } ?? 0, 1000, accuracy: 1e-6, "the days fill the rest")
        XCTAssertNil(model.day(at: gutter - 1, width: 1000), "the gutter is no day")
        XCTAssertEqual(model.day(at: gutter + 1, width: 1000), 9000)
        model.setView(.tiles)
        XCTAssertEqual(model.gutter, 0, "Tiles keeps the whole width")
    }

    func testThePointerInTheGutterOpensNoDay() {
        prefs.timeSlots = true
        let model = evenModel(reduceMotion: true)
        model.hover(x: 60, width: 1000)
        XCTAssertEqual(model.cardDay, 9000)
        model.hover(x: 20, width: 1000)
        XCTAssertNil(model.hoverDay)
        XCTAssertNil(model.cardDay, "the first day closes when the pointer goes for the hour handles")
        prefs.interaction = .click
        XCTAssertEqual(model.click(x: 20, y: 300), .none)
    }

    func testZoomAndPanMeasureFromTheGutter() {
        prefs.timeSlots = true
        let model = evenModel()
        let gutter = model.gutter
        let x = gutter + 0.25 * (1000 - gutter)
        model.magnify(0.2, at: x, width: 1000)
        XCTAssertEqual(model.span.start + 0.25 * model.span.dayCount, 9007.5, accuracy: 1e-9, "zooms at the pointer")
        let fresh = evenModel()
        fresh.pan(byPoints: (1000 - gutter) / 30, width: 1000)
        XCTAssertEqual(fresh.span.start, 9001, accuracy: 1e-9, "a day's width pans one day")
        let edge = evenModel()
        edge.magnify(0.2, at: 5, width: 1000)
        XCTAssertEqual(edge.span.start, 9000, accuracy: 1e-9, "zooming over the gutter keeps the first day")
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

    // MARK: Tiles

    private func month(_ model: TimelineModel) -> [Int?] { [model.monthGrid.month.year, model.monthGrid.month.month] }

    /// 1000 × 600 pt canvas.
    private let tilesSize = CGSize(width: 1000, height: 600)

    func testTilesArrowsMoveByMonth() {
        let model = makeModel()
        model.setView(.tiles)
        XCTAssertEqual(month(model), [2026, 12])
        model.key(.left)
        XCTAssertEqual(month(model), [2026, 11])
        model.key(.right)
        model.key(.right)
        XCTAssertEqual(month(model), [2027, 1])
        model.key(.today)
        XCTAssertEqual(month(model), [2026, 12])

        // From the last days of a long month into a short one, and back.
        model.setView(.timeline)
        model.span = TimeSpan(start: Double(day(2027, 1, 21)), dayCount: 21)  // middle: Jan 31
        model.setView(.tiles)
        XCTAssertEqual(month(model), [2027, 1])
        model.key(.right)
        XCTAssertEqual(month(model), [2027, 2])
        model.key(.right)
        XCTAssertEqual(month(model), [2027, 3])
        model.key(.left)
        model.key(.left)
        model.key(.left)
        XCTAssertEqual(month(model), [2026, 12])
    }

    func testTilesZoomDisabled() {
        let model = makeModel()
        model.setView(.tiles)
        let span = model.span
        model.key(.zoomIn)
        model.key(.zoomOut)
        model.scroll(dx: 0, dy: -400, at: 500, width: 1000, precise: true)
        model.scroll(dx: 0, dy: 3, at: 500, width: 1000, precise: false)
        model.magnify(0.5, at: 500, width: 1000)
        XCTAssertEqual(model.span, span)
        XCTAssertEqual(month(model), [2026, 12])
    }

    func testSwitchingViewsKeepsMonth() {
        let model = makeModel()
        let midMarch = TimeSpan(start: Double(day(2026, 3, 5)), dayCount: 21)  // middle: March 15
        model.span = midMarch
        model.setView(.tiles)
        XCTAssertEqual(prefs.view, .tiles)
        XCTAssertEqual(month(model), [2026, 3])
        XCTAssertEqual(model.visibleSpan, TimeSpan(start: Double(day(2026, 3, 1)), dayCount: 31),
                       "the overview band outlines the month")
        XCTAssertEqual(model.overviewYear, 2026)
        model.setView(.timeline)
        XCTAssertEqual(model.span, midMarch)
        XCTAssertEqual(model.visibleSpan, midMarch)

        // A month moved in Tiles is where Timeline comes back to.
        model.setView(.tiles)
        model.key(.right)
        model.setView(.timeline)
        let middle = Int((model.span.start + model.span.dayCount / 2).rounded(.down))
        XCTAssertEqual(indexer.components(middle).month, 4)
        XCTAssertEqual(model.span.dayCount, 21)
    }

    func testTilesSwipeMovesOneMonthPerGesture() {
        let model = makeModel()
        model.setView(.tiles)
        _ = model.scrollGestureEvent(began: true, phaseless: false, at: 1)
        for _ in 0..<20 { model.scroll(dx: 15, dy: 0, at: 500, width: 1000, precise: true) }
        XCTAssertEqual(month(model), [2027, 1], "a swipe (with its momentum) moves one month")
        _ = model.scrollGestureEvent(began: true, phaseless: false, at: 2)
        model.scroll(dx: -5, dy: 0, at: 500, width: 1000, precise: true)
        XCTAssertEqual(month(model), [2027, 1], "a nudge doesn't move")
        for _ in 0..<10 { model.scroll(dx: -15, dy: 0, at: 500, width: 1000, precise: true) }
        XCTAssertEqual(month(model), [2026, 12])
        model.scroll(dx: 0, dy: -1, at: 500, width: 1000, precise: false, shift: true)
        XCTAssertEqual(month(model), [2026, 11], "a Shift+wheel notch moves one month")
    }

    func testTilesSlideGrowsTheHoveredTile() {
        let model = makeModel()
        model.setView(.tiles)
        let dec10 = day(2026, 12, 10)
        let even = model.tiles(size: tilesSize)
        let tile = even.first { $0.day == dec10 }!
        XCTAssertEqual(even.map(\.rect.minY).min()!, Theme.Tiles.weekdayHeader, accuracy: 1e-9,
                       "tiles sit below the weekday header")
        XCTAssertEqual(even.map(\.rect.maxY).max()!, 600, accuracy: 1e-9)
        model.hover(at: CGPoint(x: tile.rect.midX, y: tile.rect.midY), size: tilesSize)
        XCTAssertTrue(model.isAnimating)
        for _ in 0..<60 { _ = model.step(dt: 1.0 / 120) }
        XCTAssertEqual(model.progress, 1)
        XCTAssertEqual(model.cardDay, dec10)
        let open = model.tiles(size: tilesSize).first { $0.day == dec10 }!
        XCTAssertGreaterThan(open.rect.width, tile.rect.width * 1.4)
        XCTAssertGreaterThan(open.rect.height, tile.rect.height * 1.4)

        // To the next tile: the focus glides there (it doesn't jump).
        let next = model.tiles(size: tilesSize).first { $0.day == dec10 + 1 }!
        model.hover(at: CGPoint(x: next.rect.midX, y: next.rect.midY), size: tilesSize)
        _ = model.step(dt: 1.0 / 120)
        XCTAssertTrue(model.isAnimating)
        for _ in 0..<60 { _ = model.step(dt: 1.0 / 120) }
        XCTAssertEqual(model.cardDay, dec10 + 1)

        model.hover(at: nil, size: tilesSize)
        for _ in 0..<60 { _ = model.step(dt: 1.0 / 120) }
        XCTAssertEqual(model.progress, 0)
        XCTAssertNil(model.cardDay)
        XCTAssertEqual(model.tiles(size: tilesSize).map(\.rect), even.map(\.rect))
    }

    func testTilesClickOpensATileInPlace() {
        prefs.interaction = .click
        let model = makeModel()
        model.setView(.tiles)
        model.width = Double(tilesSize.width)
        model.height = Double(tilesSize.height)
        let dec10 = day(2026, 12, 10)
        let tile = model.tiles(size: tilesSize).first { $0.day == dec10 }!
        model.hover(at: CGPoint(x: tile.rect.midX, y: tile.rect.midY), size: tilesSize)
        XCTAssertEqual(model.hoverCardDay, dec10)
        XCTAssertEqual(model.progress, 0, "Click: nothing moves on hover")
        XCTAssertEqual(model.click(x: tile.rect.midX, y: tile.rect.midY), .toggledDay(dec10))
        XCTAssertEqual(model.cardDay, dec10)
        XCTAssertNil(model.hoverCardDay)
        let open = model.tiles(size: tilesSize).first { $0.day == dec10 }!
        XCTAssertGreaterThan(open.rect.width, tile.rect.width * 1.4)
        XCTAssertEqual(model.click(x: open.rect.midX, y: open.rect.midY), .toggledDay(dec10))
        XCTAssertNil(model.cardDay)

        _ = model.click(x: tile.rect.midX, y: tile.rect.midY)
        model.key(.right)
        XCTAssertNil(model.openDay, "a new month starts closed")
        XCTAssertEqual(model.progress, 0)
    }

    // MARK: Fix round (Task 8)

    /// Smooth-scrolling mouse drivers send precise deltas with no gesture phases: every flick (after a pause)
    /// is its own gesture, so Tiles keeps turning months, one per flick.
    func testTilesPhaselessScrollsTurnMoreThanOneMonth() {
        let model = makeModel()
        model.setView(.tiles)
        var t = 100.0
        func flick(_ dx: Double) {
            for _ in 0..<10 {
                t += 1.0 / 60
                _ = model.scrollGestureEvent(began: false, phaseless: true, at: t)
                model.scroll(dx: dx, dy: 0, at: 500, width: 1000, precise: true)
            }
            t += 0.5  // the hand rests
        }
        flick(15)
        XCTAssertEqual(month(model), [2027, 1], "one flick, one month")
        flick(15)
        XCTAssertEqual(month(model), [2027, 2])
        flick(-15)
        XCTAssertEqual(month(model), [2027, 1])
    }

    func testScrollGestureBoundaries() {
        let model = makeModel()
        XCTAssertTrue(model.scrollGestureEvent(began: false, phaseless: true, at: 10), "first phaseless event")
        XCTAssertFalse(model.scrollGestureEvent(began: false, phaseless: true, at: 10.1), "same stream")
        XCTAssertTrue(model.scrollGestureEvent(began: false, phaseless: true, at: 11), "after a pause")
        XCTAssertTrue(model.scrollGestureEvent(began: true, phaseless: false, at: 11.01), "trackpad began")
        XCTAssertFalse(model.scrollGestureEvent(began: false, phaseless: false, at: 13),
                       "a trackpad's changed/momentum events never start a gesture, however slow")
    }

    /// The store can clear the selection itself (the event went away): the pointer position held while the
    /// details were open must not be replayed later.
    func testHeldHoverDoesNotOutliveTheFreeze() {
        let model = evenModel()
        let x = openSlide(model)
        model.hitRegions = [HitRegion(rect: CGRect(x: x - 5, y: 100, width: 10, height: 20), eventID: "e1")]
        XCTAssertEqual(model.click(x: x, y: 110), .event("e1"))
        model.hover(x: nil, width: 1000)  // held: the pointer left
        model.calendars.selectedEventID = nil  // the store dropped the event, not the model
        model.hover(x: x, width: 1000)  // back over the open day
        for _ in 0..<60 { _ = model.step(dt: 1.0 / 120) }
        XCTAssertEqual(model.click(x: x, y: 110), .event("e1"))
        model.selectedEventID = nil  // closed with the pointer still over the day
        for _ in 0..<60 { _ = model.step(dt: 1.0 / 120) }
        XCTAssertEqual(model.progress, 1, "a stale held pointer closed the slide")
        XCTAssertEqual(model.cardDay, 9008)
    }

    func testTilesWeekdayStripKeepsTheSlide() {
        let model = makeModel()
        model.setView(.tiles)
        let dec10 = day(2026, 12, 10)
        let tile = model.tiles(size: tilesSize).first { $0.day == dec10 }!
        model.hover(at: CGPoint(x: tile.rect.midX, y: tile.rect.midY), size: tilesSize)
        for _ in 0..<60 { _ = model.step(dt: 1.0 / 120) }
        let column = model.tiles(size: tilesSize).first { $0.day == dec10 }!
        model.hover(at: CGPoint(x: column.rect.midX, y: Theme.Tiles.weekdayHeader / 2), size: tilesSize)
        for _ in 0..<60 { _ = model.step(dt: 1.0 / 120) }
        XCTAssertEqual(model.progress, 1, "the weekday strip collapsed the slide")
        XCTAssertEqual(model.cardDay, model.monthGrid.weeks[0][tile.col], "the strip opens the column's first week")
    }

    // MARK: Hour range in the calendar (spec goal 16)

    func testDraggingTheStartHandleSnapsToWholeHours() {
        let model = makeModel()
        // 0–24 over 480 pt: 20 pt per hour.
        model.dragHourHandle(.start, toY: 165, height: 480)  // 8.25 h
        XCTAssertEqual(prefs.hourRange, HourRange(start: 8, end: 24))
        model.dragHourHandle(.start, toY: 175, height: 480)  // 8.75 h → 9
        XCTAssertEqual(prefs.hourStart, 9)
        model.endHourDrag()
    }

    func testHourDragKeepsTheMappingItStartedWith() {
        let model = makeModel()
        prefs.hourRange = HourRange(start: 8, end: 20)  // 12 h over 480 pt: 40 pt per hour
        model.dragHourHandle(.end, toY: 400, height: 480)  // 8 + 10 = 18
        XCTAssertEqual(prefs.hourEnd, 18)
        // The range changed under the pointer; the drag still maps y with the range it started with.
        model.dragHourHandle(.end, toY: 440, height: 480)  // 8 + 11 = 19
        XCTAssertEqual(prefs.hourEnd, 19)
        model.endHourDrag()
        // A new drag maps with the new range (8–19: 11 h over 440 pt = 40 pt per hour).
        model.dragHourHandle(.end, toY: 400, height: 440)
        XCTAssertEqual(prefs.hourEnd, 18)
    }

    func testHourDragKeepsAtLeastFourHours() {
        let model = makeModel()
        prefs.hourRange = HourRange(start: 8, end: 18)
        model.dragHourHandle(.start, toY: 1000, height: 480)  // far below the end
        XCTAssertEqual(prefs.hourRange, HourRange(start: 14, end: 18))
        model.endHourDrag()
        model.dragHourHandle(.end, toY: -1000, height: 480)  // far above the start
        XCTAssertEqual(prefs.hourRange, HourRange(start: 14, end: 18))
        model.endHourDrag()
        // Prefs never hold a range under 4 h (it grows when set); a drag keeps it that way.
        prefs.hourRange = HourRange(start: 10, end: 12)
        XCTAssertEqual(prefs.hourRange, HourRange(start: 10, end: 14))
        model.dragHourHandle(.start, toY: 0, height: 480)
        XCTAssertEqual(prefs.hourRange, HourRange(start: 10, end: 14))
        model.endHourDrag()
    }

    func testHourDragClampsToTheDay() {
        let model = makeModel()
        prefs.hourRange = HourRange(start: 6, end: 22)
        model.dragHourHandle(.start, toY: -5000, height: 480)
        XCTAssertEqual(prefs.hourStart, 0)
        model.endHourDrag()
        model.dragHourHandle(.end, toY: 5000, height: 480)
        XCTAssertEqual(prefs.hourEnd, 24)
        model.endHourDrag()
    }

    func testDoubleClickResetsTheHourRange() {
        let model = makeModel()
        prefs.hourRange = HourRange(start: 7, end: 19)
        model.resetHourRange()
        XCTAssertEqual(prefs.hourRange, .all)
    }

    func testNudgingTheHourRange() {
        let model = makeModel()
        prefs.hourRange = HourRange(start: 8, end: 12)
        model.nudgeHour(.start, by: 1)
        XCTAssertEqual(prefs.hourStart, 8, "start can't come within 4 h of the end")
        model.nudgeHour(.start, by: -1)
        XCTAssertEqual(prefs.hourStart, 7)
        model.nudgeHour(.end, by: 1)
        XCTAssertEqual(prefs.hourEnd, 13)
        model.nudgeHour(.end, by: -2)
        XCTAssertEqual(prefs.hourEnd, 11)
        model.nudgeHour(.end, by: -1)
        XCTAssertEqual(prefs.hourEnd, 11)
        prefs.hourRange = .all
        model.nudgeHour(.start, by: -1)
        model.nudgeHour(.end, by: 1)
        XCTAssertEqual(prefs.hourRange, .all)
        XCTAssertFalse(HourRange.all.canNudge(.start, by: -1))
        XCTAssertTrue(HourRange.all.canNudge(.start, by: 1))
        XCTAssertFalse(HourRange.all.canNudge(.end, by: 1))
        XCTAssertTrue(HourRange.all.canNudge(.end, by: -1))
    }

    // MARK: First day of the week (spec goal 17)

    func testFirstWeekdayChangesTheMonthGrid() {
        let model = makeModel()
        model.setView(.tiles)
        let cal = indexer.calendar
        prefs.firstWeekday = 1
        XCTAssertEqual(cal.component(.weekday, from: indexer.startOfDay(model.monthGrid.weeks[0][0])), 1)
        prefs.firstWeekday = 2
        XCTAssertEqual(cal.component(.weekday, from: indexer.startOfDay(model.monthGrid.weeks[0][0])), 2)
        prefs.firstWeekday = 7
        XCTAssertEqual(cal.component(.weekday, from: indexer.startOfDay(model.monthGrid.weeks[0][0])), 7)
        XCTAssertTrue(model.monthGrid.weeks.joined().contains(day(2026, 12, 1)))
        prefs.firstWeekday = 0
        XCTAssertEqual(model.firstWeekday, indexer.firstWeekday)
    }

    // MARK: Day selection and the summary hook (0.3.0)

    func testSelectionFollowsTheDragBothWays() {
        let model = evenModel()
        XCTAssertNil(model.selection)
        model.beginSelection(day: 9010)
        XCTAssertNil(model.selection, "a click on a date shows no selection")
        model.extendSelection(to: 9013)
        XCTAssertEqual(model.selection, 9010...9013)
        model.extendSelection(to: 9007)
        XCTAssertEqual(model.selection, 9007...9010, "dragging back past the start selects the other way")
        XCTAssertEqual(model.endSelection(), 9007...9010)
        XCTAssertEqual(model.selection, 9007...9010, "stays shown until cleared")
        model.extendSelection(to: 9020)  // no drag in progress any more
        XCTAssertEqual(model.selection, 9007...9010)
        model.clearSelection()
        XCTAssertNil(model.selection)
    }

    func testShowDaySummaryCallsTheHook() {
        let model = evenModel()
        model.showDaySummary(day: 9005)  // no handler yet: only logged, must not crash
        var asked: [Int] = []
        model.onShowDaySummary = { asked.append($0) }
        model.showDaySummary(day: 9006)
        XCTAssertEqual(asked, [9006])
    }

    func testSummaryOpensMovesAndFollowsInTheTimeline() {
        let model = evenModel()  // days 9000…9029
        XCTAssertNil(model.summaryDay)
        model.showDaySummary(day: 9010)
        XCTAssertEqual(model.summaryDay, 9010)
        XCTAssertEqual(model.span.start, 9000, "a visible day doesn't move the span")
        model.moveSummary(by: 1)
        XCTAssertEqual(model.summaryDay, 9011)
        model.showDaySummary(day: 9029)
        model.moveSummary(by: 1)  // 9030 is past the span: the span follows and keeps its width
        XCTAssertEqual(model.summaryDay, 9030)
        XCTAssertTrue(model.span.visibleDays.contains(9030))
        XCTAssertEqual(model.span.dayCount, 30)
        model.moveSummary(by: -1)
        XCTAssertEqual(model.summaryDay, 9029)
        model.closeSummary()
        XCTAssertNil(model.summaryDay)
        model.moveSummary(by: 1)  // closed: nothing happens
        XCTAssertNil(model.summaryDay)
    }

    func testSpaceOpensTheSummaryOfTheHoveredOrOpenDay() {
        let model = evenModel()
        model.key(.summary)
        XCTAssertEqual(model.summaryDay, 9015, "no hovered or open day: the middle of the span, no jump to today")
        XCTAssertEqual(model.span.start, 9000)
        model.closeSummary()
        model.span = TimeSpan(start: 9000, dayCount: 30)  // the summary moved the span to today
        model.hover(x: 500, width: 1000)  // day 9015
        XCTAssertEqual(model.targetDay, 9015)
        model.key(.summary)
        XCTAssertEqual(model.summaryDay, 9015)
    }

    func testSummaryInTilesShowsTheDaysMonth() {
        let model = makeModel()
        model.setView(.tiles)
        let jan = day(2027, 1, 15)
        model.showDaySummary(day: jan)
        XCTAssertTrue(model.monthGrid.monthDays.contains(jan))
    }

    func testViewMenuSummaryNeedsTheCanvasKey() {
        var state = ViewMenuState(view: .timeline, interaction: .slide, timeSlots: false, sidebarVisible: false, dayCount: 30)
        XCTAssertTrue(state.canSummarize)
        state.canvasKey = false
        XCTAssertFalse(state.canSummarize, "Space must stay with another window's controls")
        state.canvasKey = true
        state.canvasShown = false
        XCTAssertFalse(state.canSummarize)
    }

    func testSpaceReturnAndEnterAreSummaryKeys() {
        func key(_ code: UInt16, _ chars: String) -> NSEvent {
            NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [], timestamp: 0, windowNumber: 0,
                             context: nil, characters: chars, charactersIgnoringModifiers: chars, isARepeat: false,
                             keyCode: code)!
        }
        XCTAssertEqual(TimelineKey.from(key(49, " ")), .summary)
        XCTAssertEqual(TimelineKey.from(key(36, "\r")), .summary)
        XCTAssertEqual(TimelineKey.from(key(76, "\u{3}")), .summary)
    }

    func testClickOnADateEndsAsASingleDayAndSetSelectionShowsARange() {
        let model = evenModel()
        model.beginSelection(day: 9004)
        XCTAssertNil(model.selection)
        XCTAssertEqual(model.endSelection(), 9004...9004)
        model.setSelection(9005...9006)
        XCTAssertEqual(model.selection, 9005...9006)
        model.beginSelection(day: 9010)  // a new drag drops the old selection until it spans two days
        XCTAssertNil(model.selection)
    }

    func testThreeOverlappingLabelledHighlightsKeepARowForEvents() {
        let model = evenModel()
        func h(_ label: String) -> Highlight {
            Highlight(label: label, color: .blue, start: CalendarDate(day: 9005, indexer: indexer),
                      end: CalendarDate(day: 9008, indexer: indexer))
        }
        for label in ["a", "b", "c", "d"] { prefs.addHighlight(h(label)) }
        let data = TimelineData(model: model, store: model.calendars, prefs: prefs)
        let frame = data.frame(size: CGSize(width: 1000, height: 600), text: TextCache())
        XCTAssertEqual(frame.allDayRows, TimelineData.maxPillRows, "two pill rows, no more")
        let pills = frame.allDay.filter(\.isHighlight)
        XCTAssertEqual(pills.filter { $0.id != "highlights-more" }.count, 2)
        XCTAssertEqual(pills.first { $0.id == "highlights-more" }?.title, "+2")
        XCTAssertLessThan(frame.allDayRows, Theme.Size.allDayMaxRows, "room left for an event row")
    }

    func testTilesWeekKeepsARowForAllDayEventsAndCountsWhatIsHidden() async {
        let all = CalEvent(id: "trip", calendarID: "work", title: "Trip", start: date(2026, 12, 9), end: date(2026, 12, 11),
                           isAllDay: true, location: nil, notes: nil, url: nil, attendees: [], calendarURL: nil)
        let source = StubSource(calendars: [CalendarInfo(id: "work", title: "Work", color: RGBA(r: 0, g: 0, b: 1),
                                                         sourceID: "g", sourceTitle: "G")], events: [all])
        let store = CalendarStore(source: source, indexer: indexer, prefs: prefs)
        let now = date(2026, 12, 9, 10, 30)
        let model = TimelineModel(indexer: indexer, prefs: prefs, store: store, reduceMotion: false, clock: { now })
        model.setView(.tiles)
        model.span = TimeSpan.month(containing: day(2026, 12, 9), indexer: indexer)
        await store.waitForLoads()
        for label in ["Sprint", "Offsite"] {  // two overlapping labelled highlights over the same week
            prefs.addHighlight(Highlight(label: label, color: .blue,
                                         start: CalendarDate(day: day(2026, 12, 7), indexer: indexer),
                                         end: CalendarDate(day: day(2026, 12, 11), indexer: indexer)))
        }
        let data = TimelineData(model: model, store: store, prefs: prefs)
        let frame = data.tilesFrame(size: CGSize(width: 1000, height: 700), text: TextCache())
        let row = model.monthGrid.weeks.firstIndex { $0.contains(day(2026, 12, 9)) }!
        let bars = frame.allDay[row]
        XCTAssertEqual(bars.filter { $0.isHighlight && $0.id != "highlights-more" }.count, 1, "one pill row in a tile")
        XCTAssertEqual(bars.first { $0.id == "highlights-more" }?.title, "+1")
        let event = bars.first { $0.id == "trip" }
        XCTAssertNotNil(event)
        XCTAssertLessThan(event?.row ?? 99, Theme.Tiles.allDayMaxRows, "the event keeps a visible row")
    }
}
