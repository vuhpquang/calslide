import CalSlideCore
import Foundation
import XCTest
@testable import CalSlide

/// A time-zone or locale change while the app runs (0.3.0 leftover): no restart, the visible date stays.
@MainActor
final class CalendarChangeTests: XCTestCase {
    private var suiteName = ""
    private var defaults: UserDefaults!

    override func setUp() async throws {
        suiteName = "calslide.tests.calendarchange.\(UUID().uuidString)"
        defaults = UserDefaults(suiteName: suiteName)
    }

    override func tearDown() async throws {
        defaults.removePersistentDomain(forName: suiteName)
    }

    private func calendar(_ tz: String, locale: String = "en_US") -> Calendar {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = TimeZone(identifier: tz)!
        c.locale = Locale(identifier: locale)
        return c
    }

    private func makeEnv(_ cal: Calendar) -> (AppEnvironment, StubSource) {
        let hcm = cal
        let event = CalEvent(id: "e", calendarID: "work", title: "Standup",
                             start: hcm.date(from: DateComponents(year: 2026, month: 12, day: 9, hour: 9))!,
                             end: hcm.date(from: DateComponents(year: 2026, month: 12, day: 9, hour: 10))!, isAllDay: false,
                             location: nil, notes: nil, url: nil, attendees: [], calendarURL: nil)
        let source = StubSource(calendars: [CalendarInfo(id: "work", title: "Work", color: RGBA(r: 0, g: 0, b: 1),
                                                         sourceID: "g", sourceTitle: "G")], events: [event])
        let now = hcm.date(from: DateComponents(year: 2026, month: 12, day: 9, hour: 10, minute: 30))!
        return (AppEnvironment(source: source, defaults: defaults, calendar: cal, reduceMotion: false, clock: { now }), source)
    }

    func testVisibleDateAndSummaryDayStayAfterAZoneChange() async {
        let (env, _) = makeEnv(calendar("Asia/Ho_Chi_Minh"))
        let model = env.timeline
        model.span = TimeSpan.month(containing: model.today, indexer: env.indexer)
        model.showDaySummary(day: model.today)
        await env.store.waitForLoads()
        let middleBefore = CalendarDate(day: model.middleDay, indexer: env.indexer)
        let generation = env.indexer.generation

        env.useCalendar(calendar("America/Los_Angeles"))
        await env.store.waitForLoads()

        XCTAssertGreaterThan(env.indexer.generation, generation)
        XCTAssertEqual(CalendarDate(day: model.middleDay, indexer: env.indexer), middleBefore, "the visible date stays")
        XCTAssertEqual(model.span.dayCount, 31, "same zoom")
        XCTAssertEqual(model.summaryDay.map { CalendarDate(day: $0, indexer: env.indexer).string }, "2026-12-09")
        XCTAssertEqual(env.indexer.calendar.timeZone.identifier, "America/Los_Angeles")
    }

    func testEventsAreRebucketedInTheNewZone() async {
        let (env, _) = makeEnv(calendar("Asia/Ho_Chi_Minh"))
        let model = env.timeline
        model.span = TimeSpan.month(containing: model.today, indexer: env.indexer)
        await env.store.waitForLoads()
        let dec9 = CalendarDate(string: "2026-12-09")!
        XCTAssertEqual(env.store.dayEvents(dec9.dayIndex(indexer: env.indexer)).timed.map(\.id), ["e"])

        // 09:00 in Ho Chi Minh is 18:00 the day before in Los Angeles.
        env.useCalendar(calendar("America/Los_Angeles"))
        await env.store.waitForLoads()
        XCTAssertEqual(env.store.dayEvents(dec9.dayIndex(indexer: env.indexer)).timed, [])
        XCTAssertEqual(env.store.dayEvents(dec9.dayIndex(indexer: env.indexer) - 1).timed.map(\.id), ["e"])
    }

    func testDataSnapshotsRebuildHeadersAndHighlightsForTheNewZone() async {
        let (env, _) = makeEnv(calendar("Asia/Ho_Chi_Minh", locale: "en_US"))
        let model = env.timeline
        model.span = TimeSpan.month(containing: model.today, indexer: env.indexer)
        env.prefs.addHighlight(Highlight(label: "Trip", color: .teal, start: CalendarDate(string: "2026-12-10")!,
                                         end: CalendarDate(string: "2026-12-11")!))
        await env.store.waitForLoads()
        let data = TimelineData(model: model, store: env.store, prefs: env.prefs)
        let size = CGSize(width: 1200, height: 600)
        var frame = data.frame(size: size, text: TextCache())
        let dec10 = CalendarDate(string: "2026-12-10")!.dayIndex(indexer: env.indexer)
        XCTAssertEqual(frame.tints[dec10], .teal)
        XCTAssertEqual(frame.headers[dec10]?.weekdayShort, "Thu")

        env.useCalendar(calendar("Pacific/Auckland", locale: "fr_FR"))
        await env.store.waitForLoads()
        frame = data.frame(size: size, text: TextCache())
        let newDec10 = CalendarDate(string: "2026-12-10")!.dayIndex(indexer: env.indexer)
        XCTAssertEqual(frame.tints[newDec10], .teal, "the highlight still covers the same dates")
        XCTAssertNil(frame.tints[newDec10 - 1])
        XCTAssertEqual(frame.headers[newDec10]?.weekdayShort, "jeu.", "headers follow the new locale")
    }
}

extension CalendarChangeTests {
    func testANotificationThatChangesNothingKeepsTheViewsAsTheyAre() async {
        let cal = calendar("Asia/Ho_Chi_Minh")
        let (env, _) = makeEnv(cal)
        env.timeline.span = TimeSpan.month(containing: env.timeline.today, indexer: env.indexer)
        await env.store.waitForLoads()
        env.timeline.showDaySummary(day: env.timeline.today)
        let generation = env.indexer.generation
        let revision = env.store.revision
        env.useCalendar(cal)
        XCTAssertEqual(env.indexer.generation, generation)
        XCTAssertEqual(env.store.revision, revision, "nothing was dropped or refetched")
        XCTAssertNotNil(env.timeline.summaryDay, "the open summary stays")
    }
}
