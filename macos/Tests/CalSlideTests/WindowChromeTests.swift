import CalSlideCore
import Foundation
import XCTest
@testable import CalSlide

/// Task 9's rules: the View menu's state, which content the window shows, the sidebar's groups, the hour
/// range in Prefs, and saving/restoring the visible span.
@MainActor
final class WindowChromeTests: XCTestCase {
    private var suiteName = ""
    private var defaults: UserDefaults!
    private var prefs: Prefs!
    private let indexer: DayIndexer = {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = TimeZone(identifier: "Asia/Ho_Chi_Minh")!
        return DayIndexer(calendar: cal)
    }()

    override func setUp() async throws {
        suiteName = "calslide.tests.chrome.\(UUID().uuidString)"
        defaults = UserDefaults(suiteName: suiteName)
        prefs = Prefs(defaults: defaults, reduceMotion: false)
    }

    override func tearDown() async throws {
        defaults.removePersistentDomain(forName: suiteName)
        defaults = nil
        prefs = nil
    }

    private func makeModel(source: StubSource = StubSource(calendars: [], events: [])) -> TimelineModel {
        let store = CalendarStore(source: source, indexer: indexer, prefs: prefs)
        let now = indexer.calendar.date(from: DateComponents(year: 2026, month: 12, day: 9, hour: 10))!
        return TimelineModel(indexer: indexer, prefs: prefs, store: store, reduceMotion: false, clock: { now })
    }

    // MARK: View menu

    private func menu(view: ViewMode = .timeline, interaction: Interaction = .slide, timeSlots: Bool = false,
                      sidebar: Bool = false, days: Double = 31) -> ViewMenuState {
        ViewMenuState(view: view, interaction: interaction, timeSlots: timeSlots, sidebarVisible: sidebar,
                      dayCount: days)
    }

    func testZoomIsEnabledInTheTimelineInsideTheLimits() {
        XCTAssertTrue(menu().canZoomIn)
        XCTAssertTrue(menu().canZoomOut)
    }

    func testZoomStopsAtTheLimits() {
        XCTAssertFalse(menu(days: TimeSpan.minDays).canZoomIn)
        XCTAssertTrue(menu(days: TimeSpan.minDays).canZoomOut)
        XCTAssertFalse(menu(days: TimeSpan.maxDays).canZoomOut)
        XCTAssertTrue(menu(days: TimeSpan.maxDays).canZoomIn)
    }

    func testZoomIsDisabledInTiles() {
        XCTAssertFalse(menu(view: .tiles).canZoomIn)
        XCTAssertFalse(menu(view: .tiles).canZoomOut)
    }

    func testCommandEqualsIsTheHiddenZoomInAlternate() {
        XCTAssertTrue(ZoomInAlternate.matches(characters: "=", modifiers: [.command]))
        XCTAssertFalse(ZoomInAlternate.matches(characters: "=", modifiers: []), "plain = is the canvas's own key")
        XCTAssertFalse(ZoomInAlternate.matches(characters: "=", modifiers: [.command, .option]))
        XCTAssertFalse(ZoomInAlternate.matches(characters: "+", modifiers: [.command, .shift]), "⌘+ is the menu item")
        XCTAssertFalse(ZoomInAlternate.matches(characters: "-", modifiers: [.command]))
    }

    func testHourRangeItemsStopAtTheirLimits() {
        var state = menu(timeSlots: true)
        state.hours = .all
        XCTAssertFalse(state.canNudge(.start, by: -1))
        XCTAssertTrue(state.canNudge(.start, by: 1))
        XCTAssertFalse(state.canNudge(.end, by: 1))
        XCTAssertFalse(state.canResetHours)
        state.hours = HourRange(start: 8, end: 12)
        XCTAssertFalse(state.canNudge(.start, by: 1), "4 h at least")
        XCTAssertFalse(state.canNudge(.end, by: -1))
        XCTAssertTrue(state.canResetHours)
        state.canvasShown = false
        XCTAssertFalse(state.canNudge(.start, by: -1))
        XCTAssertFalse(state.canResetHours)
    }

    func testHourRangeItemsNeedTimeSlots() {
        var state = menu(timeSlots: false)
        state.hours = HourRange(start: 8, end: 20)
        XCTAssertFalse(state.canNudge(.start, by: -1))
        XCTAssertFalse(state.canNudge(.end, by: 1))
        XCTAssertFalse(state.canResetHours)
        state.timeSlots = true
        XCTAssertTrue(state.canNudge(.start, by: -1))
        XCTAssertTrue(state.canResetHours)
    }

    func testMondayWeeksAreISOWeeks() {
        var us = Calendar(identifier: .gregorian)
        us.timeZone = TimeZone(identifier: "UTC")!
        us.firstWeekday = 1
        us.minimumDaysInFirstWeek = 1
        let jan1 = us.date(from: DateComponents(year: 2027, month: 1, day: 1))!  // a Friday
        let monday = TimelineData.weekCalendar(base: us, firstWeekday: 2)
        XCTAssertEqual(monday.minimumDaysInFirstWeek, 4)
        XCTAssertEqual(monday.component(.weekOfYear, from: jan1), 53, "ISO 8601: 1 Jan 2027 is in week 53 of 2026")
        let sunday = TimelineData.weekCalendar(base: us, firstWeekday: 1)
        XCTAssertEqual(sunday.minimumDaysInFirstWeek, 1, "other first days keep the calendar's rule")
    }

    func testCalendarsPaneSaysWhereToTurnAccessOn() {
        XCTAssertTrue(CalendarsPane.emptyMessage(.denied)
            .contains("Turn on calendar access in System Settings → Privacy & Security → Calendars"))
        XCTAssertTrue(CalendarsPane.emptyMessage(.notDetermined).contains("Allow access in the main window"))
        XCTAssertTrue(CalendarsPane.emptyMessage(.granted).contains("Internet Accounts"))
    }

    func testMenuTitlesFollowTheState() {
        XCTAssertEqual(menu(interaction: .slide).interactionToggleTitle, "Switch to Click")
        XCTAssertEqual(menu(interaction: .click).interactionToggleTitle, "Switch to Slide")
        XCTAssertEqual(menu(interaction: .slide).otherInteraction, .click)
        XCTAssertEqual(menu(interaction: .click).otherInteraction, .slide)
    }

    func testMenuStateReadsTheModel() {
        let model = makeModel()
        prefs.view = .tiles
        prefs.interaction = .click
        prefs.timeSlots = true
        prefs.sidebarVisible = true
        let state = ViewMenuState(prefs: prefs, span: model.span)
        XCTAssertEqual(state, menu(view: .tiles, interaction: .click, timeSlots: true, sidebar: true, days: 31))
    }

    func testTheModelTitleUsesSpanTitle() {
        let model = makeModel()
        model.span = TimeSpan(start: Double(indexer.index(of: indexer.calendar.date(
            from: DateComponents(year: 2026, month: 12, day: 28))!)), dayCount: 7)
        XCTAssertTrue(model.title.contains("2026") && model.title.contains("2027"), model.title)
    }

    func testTheTitleFollowsTheViewSwitch() {
        let model = makeModel()
        model.span = TimeSpan(start: Double(indexer.index(of: indexer.calendar.date(
            from: DateComponents(year: 2026, month: 12, day: 28))!)), dayCount: 7)
        let week = model.title
        model.setView(.tiles)
        XCTAssertNotEqual(model.title, week, "Tiles names one month")
        model.setView(.timeline)
        XCTAssertEqual(model.title, week)
    }

    // MARK: Window content

    func testContentFollowsAccessAndCalendars() {
        XCTAssertEqual(ContentState.make(access: .notDetermined, calendarCount: 0), .requestAccess)
        XCTAssertEqual(ContentState.make(access: .denied, calendarCount: 0), .denied)
        XCTAssertEqual(ContentState.make(access: .granted, calendarCount: 0), .noCalendars)
        XCTAssertEqual(ContentState.make(access: .granted, calendarCount: 3), .canvas)
    }

    // MARK: Calendar groups

    private func cal(_ id: String, _ title: String, source: String, _ sourceTitle: String) -> CalendarInfo {
        CalendarInfo(id: id, title: title, color: RGBA(r: 0, g: 0, b: 0), sourceID: source, sourceTitle: sourceTitle)
    }

    func testCalendarsGroupBySourceSortedByTitle() {
        let groups = CalendarGroup.make([
            cal("w", "Work", source: "g", "Google"),
            cal("p", "Personal", source: "i", "iCloud"),
            cal("b", "Birthdays", source: "g", "Google"),
            cal("h", "Holidays", source: "s", "Subscriptions"),
        ])
        XCTAssertEqual(groups.map(\.title), ["Google", "iCloud", "Subscriptions"])
        XCTAssertEqual(groups[0].calendars.map(\.id), ["b", "w"])
        XCTAssertEqual(groups.map(\.id), ["g", "i", "s"])
    }

    func testTwoAccountsWithTheSameNameStayApart() {
        let groups = CalendarGroup.make([cal("a", "A", source: "1", "Google"), cal("b", "B", source: "2", "Google")])
        XCTAssertEqual(groups.count, 2)
    }

    func testGroupButtonHidesWhenAllShownElseShows() {
        let group = CalendarGroup.make([cal("w", "Work", source: "g", "Google"), cal("b", "B", source: "g", "Google")])[0]
        XCTAssertEqual(group.action(hidden: []), .hideAll)
        XCTAssertEqual(group.action(hidden: ["w"]), .showAll)
        XCTAssertEqual(group.action(hidden: ["w", "b", "other"]), .showAll)
        XCTAssertEqual(CalendarGroup.Action.hideAll.title, "Hide all")
        XCTAssertEqual(CalendarGroup.Action.showAll.title, "Show all")
    }

    func testStoreHidesAndShowsAGroupAtOnce() {
        let store = CalendarStore(source: StubSource(calendars: [], events: []), indexer: indexer, prefs: prefs)
        prefs.hiddenCalendars = ["x"]
        store.setCalendars(["a", "b"], hidden: true)
        XCTAssertEqual(prefs.hiddenCalendars, ["a", "b", "x"])
        store.setCalendars(["a", "x"], hidden: false)
        XCTAssertEqual(prefs.hiddenCalendars, ["b"])
    }

    // MARK: Hour range

    func testPrefsHourRangeKeepsStartBeforeEnd() {
        prefs.hourRange = prefs.hourRange.withStart(9)
        prefs.hourRange = prefs.hourRange.withEnd(9)
        XCTAssertEqual(prefs.hourStart, 5, "4 h at least")
        XCTAssertEqual(prefs.hourEnd, 9)
        prefs.hourRange = HourRange(start: 10, end: 12)
        XCTAssertEqual(prefs.hourRange, HourRange(start: 10, end: 14), "no setter makes a range under 4 h")
    }

    func testPrefsRepairAStoredRangeThatIsBackwards() {
        defaults.set(20, forKey: Prefs.Key.hourStart)
        defaults.set(5, forKey: Prefs.Key.hourEnd)
        let loaded = Prefs(defaults: defaults, reduceMotion: false)
        XCTAssertEqual(loaded.hourRange, HourRange(start: 20, end: 24))
    }

    func testPrefsGrowAStoredRangeShorterThanFourHours() {
        defaults.set(10, forKey: Prefs.Key.hourStart)
        defaults.set(12, forKey: Prefs.Key.hourEnd)
        let loaded = Prefs(defaults: defaults, reduceMotion: false)
        XCTAssertEqual(loaded.hourRange, HourRange(start: 10, end: 14))
        XCTAssertTrue(ViewMenuState(view: .timeline, interaction: .slide, timeSlots: true, sidebarVisible: false,
                                    dayCount: 31, hours: loaded.hourRange).canNudge(.start, by: -1))
    }

    // MARK: Span persistence

    func testSpanIsSavedOnceAfterChangesSettle() async throws {
        let model = makeModel()
        var saved: [TimeSpan] = []
        let autosave = SpanAutosave(model: model, delay: .milliseconds(80)) { saved.append($0) }
        model.span = model.span.panned(byDays: 1)
        model.span = model.span.panned(byDays: 1)
        model.span = model.span.panned(byDays: 1)
        try await Task.sleep(for: .milliseconds(20))
        XCTAssertEqual(saved, [], "debounced: nothing saved while the span keeps moving")
        try await Task.sleep(for: .milliseconds(250))
        XCTAssertEqual(saved, [model.span])
        _ = autosave
    }

    func testEveryPauseSavesAgain() async throws {
        let model = makeModel()
        var saved: [TimeSpan] = []
        let autosave = SpanAutosave(model: model, delay: .milliseconds(40)) { saved.append($0) }
        model.span = model.span.panned(byDays: 1)
        try await Task.sleep(for: .milliseconds(200))
        model.span = model.span.panned(byDays: 1)
        try await Task.sleep(for: .milliseconds(200))
        XCTAssertEqual(saved.count, 2)
        XCTAssertEqual(saved.last, model.span)
        _ = autosave
    }

    func testFlushSavesAPendingSpanAtOnce() async throws {
        let model = makeModel()
        var saved: [TimeSpan] = []
        let autosave = SpanAutosave(model: model, delay: .seconds(10)) { saved.append($0) }
        model.span = model.span.panned(byDays: 2)
        await Task.yield()
        autosave.flush()
        XCTAssertEqual(saved, [model.span])
        autosave.flush()
        XCTAssertEqual(saved.count, 1, "nothing pending: flush saves nothing")
    }

    func testNoChangeSavesNothing() async throws {
        let model = makeModel()
        var saved: [TimeSpan] = []
        let autosave = SpanAutosave(model: model, delay: .milliseconds(20)) { saved.append($0) }
        try await Task.sleep(for: .milliseconds(100))
        autosave.flush()
        XCTAssertEqual(saved, [])
    }

    func testTheSavedSpanIsRestoredAtLaunch() {
        let saved = TimeSpan(start: 9_100.5, dayCount: 14)
        prefs.span = saved
        let relaunched = Prefs(defaults: defaults, reduceMotion: false)
        prefs = relaunched
        XCTAssertEqual(makeModel().span, saved)
    }
}
