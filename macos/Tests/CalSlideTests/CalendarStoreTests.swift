import CalSlideCore
import Foundation
import XCTest
@testable import CalSlide

/// A scripted event source: counts fetches, can lose events and fire `onChange` like EventKit does.
@MainActor
final class StubSource: EventSource {
    var access: CalendarAccess
    var calendarList: [CalendarInfo]
    var events: [CalEvent]
    private(set) var requests: [Range<Date>] = []
    /// Called as each fetch starts (before its results arrive).
    var onFetch: ((Range<Date>) -> Void)?
    var onChange: (@MainActor () -> Void)?

    init(access: CalendarAccess = .granted, calendars: [CalendarInfo], events: [CalEvent]) {
        self.access = access
        self.calendarList = calendars
        self.events = events
    }

    func requestAccess() async -> CalendarAccess { access }

    func calendars() -> [CalendarInfo] { access == .granted ? calendarList : [] }

    func events(in range: Range<Date>) async -> [CalEvent] {
        requests.append(range)
        onFetch?(range)
        await Task.yield()  // like a real fetch: results arrive later
        return events.filter { $0.start < range.upperBound && max($0.end, $0.start) >= range.lowerBound }
    }
}

@MainActor
final class CalendarStoreTests: XCTestCase {
    private var suiteName = ""
    private var defaults: UserDefaults!
    private var prefs: Prefs!
    private let indexer: DayIndexer = {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = TimeZone(identifier: "Asia/Ho_Chi_Minh")!
        return DayIndexer(calendar: cal)
    }()

    override func setUp() async throws {
        suiteName = "calslide.tests.store.\(UUID().uuidString)"
        defaults = UserDefaults(suiteName: suiteName)
        prefs = Prefs(defaults: defaults, reduceMotion: false)
    }

    override func tearDown() async throws {
        defaults.removePersistentDomain(forName: suiteName)
        defaults = nil
        prefs = nil
    }

    // MARK: Fixtures

    private func date(_ y: Int, _ m: Int, _ d: Int, _ h: Int = 0, _ min: Int = 0) -> Date {
        indexer.calendar.date(from: DateComponents(year: y, month: m, day: d, hour: h, minute: min))!
    }

    private func day(_ y: Int, _ m: Int, _ d: Int) -> Int { indexer.index(of: date(y, m, d)) }

    private let calendars = [
        CalendarInfo(id: "work", title: "Work", color: RGBA(r: 0.18, g: 0.49, b: 0.96),
                     sourceID: "google", sourceTitle: "Google"),
        CalendarInfo(id: "personal", title: "Personal", color: RGBA(r: 0.88, g: 0.48, b: 0.12),
                     sourceID: "icloud", sourceTitle: "iCloud"),
    ]

    private func event(_ id: String, _ cal: String, _ start: Date, _ end: Date, allDay: Bool = false,
                       title: String? = nil) -> CalEvent {
        CalEvent(id: id, calendarID: cal, title: title ?? id, start: start, end: end, isAllDay: allDay,
                 location: nil, notes: nil, url: nil, attendees: [], calendarURL: nil)
    }

    private func sampleEvents() -> [CalEvent] {
        [
            event("standup", "work", date(2026, 12, 9, 9, 30), date(2026, 12, 9, 9, 45)),
            event("review", "work", date(2026, 12, 9, 14), date(2026, 12, 9, 15)),
            event("gym", "personal", date(2026, 12, 9, 18, 30), date(2026, 12, 9, 19, 30)),
        ]
    }

    private func month(_ y: Int, _ m: Int) -> Range<Date> {
        let start = date(y, m, 1)
        return start..<indexer.calendar.date(byAdding: .month, value: 1, to: start)!
    }

    // MARK: Tests

    func testFetchesWholeMonthsOnce() async {
        let source = StubSource(calendars: calendars, events: sampleEvents())
        let store = CalendarStore(source: source, indexer: indexer, prefs: prefs)

        // Dec 2026 (31 days) widened by 31 days each side: Oct 31 … Jan 31, so Oct 2026 … Jan 2027.
        store.ensureLoaded(days: day(2026, 12, 1)...day(2026, 12, 31))
        // Overlapping, issued while the first is in flight: Nov 14 … Feb 14 adds Feb 2027 only.
        store.ensureLoaded(days: day(2026, 12, 15)...day(2027, 1, 14))
        await store.waitForLoads()
        store.ensureLoaded(days: day(2026, 12, 1)...day(2026, 12, 31))
        await store.waitForLoads()

        let expected = [month(2026, 10), month(2026, 11), month(2026, 12), month(2027, 1), month(2027, 2)]
        XCTAssertEqual(source.requests.sorted { $0.lowerBound < $1.lowerBound }, expected)
        XCTAssertEqual(store.dayEvents(day(2026, 12, 9)).timed.map(\.id), ["standup", "review", "gym"])
    }

    func testHiddenCalendarFiltered() async {
        let source = StubSource(calendars: calendars, events: sampleEvents())
        let store = CalendarStore(source: source, indexer: indexer, prefs: prefs)
        store.ensureLoaded(days: day(2026, 12, 1)...day(2026, 12, 31))
        await store.waitForLoads()
        let before = store.revision

        store.setCalendar("work", hidden: true)

        XCTAssertTrue(prefs.hiddenCalendars.contains("work"))
        XCTAssertEqual(store.dayEvents(day(2026, 12, 9)).timed.map(\.id), ["gym"])
        XCTAssertGreaterThan(store.revision, before)

        let hiddenRevision = store.revision
        store.setCalendar("work", hidden: false)
        XCTAssertEqual(store.dayEvents(day(2026, 12, 9)).timed.count, 3)
        XCTAssertGreaterThan(store.revision, hiddenRevision)
    }

    func testChangeRefetchesAndDropsVanishedSelection() async {
        let source = StubSource(calendars: calendars, events: sampleEvents())
        let store = CalendarStore(source: source, indexer: indexer, prefs: prefs)
        store.ensureLoaded(days: day(2026, 12, 1)...day(2026, 12, 31))
        await store.waitForLoads()
        store.selectedEventID = "review"
        let fetchesBefore = source.requests.count

        source.events.removeAll { $0.id == "review" }
        source.onChange?()
        XCTAssertEqual(store.selectedEventID, "review", "kept until the refetch proves it gone")
        await store.waitForLoads()

        XCTAssertNil(store.selectedEventID)
        XCTAssertEqual(store.dayEvents(day(2026, 12, 9)).timed.map(\.id), ["standup", "gym"])
        XCTAssertEqual(source.requests.count - fetchesBefore, 4, "the loaded months (Oct–Jan) are refetched")

        // A selection that survives the refetch stays.
        store.selectedEventID = "gym"
        source.onChange?()
        await store.waitForLoads()
        XCTAssertEqual(store.selectedEventID, "gym")
    }

    func testDeniedAccessHasNoEvents() async {
        let source = StubSource(access: .denied, calendars: calendars, events: sampleEvents())
        let store = CalendarStore(source: source, indexer: indexer, prefs: prefs)
        store.ensureLoaded(days: day(2026, 12, 1)...day(2026, 12, 31))
        store.ensureYearLoaded(2026)
        await store.waitForLoads()

        XCTAssertEqual(store.access, .denied)
        XCTAssertTrue(store.calendars.isEmpty)
        let d = store.dayEvents(day(2026, 12, 9))
        XCTAssertTrue(d.timed.isEmpty && d.allDay.isEmpty)
        XCTAssertTrue(source.requests.isEmpty)
    }

    func testNewCalendarVisibleByDefault() async {
        let source = StubSource(calendars: calendars, events: sampleEvents())
        let store = CalendarStore(source: source, indexer: indexer, prefs: prefs)
        store.ensureLoaded(days: day(2026, 12, 1)...day(2026, 12, 31))
        await store.waitForLoads()
        store.setCalendar("personal", hidden: true)

        source.calendarList.append(CalendarInfo(id: "football", title: "Football", color: RGBA(r: 0.55, g: 0.42, b: 0.31),
                                                sourceID: "subs", sourceTitle: "Subscriptions"))
        source.events.append(event("match", "football", date(2026, 12, 12, 16), date(2026, 12, 12, 17, 30)))
        source.onChange?()
        await store.waitForLoads()

        XCTAssertTrue(store.calendars.contains { $0.id == "football" })
        XCTAssertFalse(prefs.hiddenCalendars.contains("football"))
        XCTAssertEqual(prefs.hiddenCalendars, ["personal"])
        XCTAssertEqual(store.dayEvents(day(2026, 12, 12)).timed.map(\.id), ["match"])
    }

    func testRevisionBumpsWhenMonthsArrive() async {
        let source = StubSource(calendars: calendars, events: sampleEvents())
        let store = CalendarStore(source: source, indexer: indexer, prefs: prefs)
        let before = store.revision
        store.ensureLoaded(days: day(2026, 12, 1)...day(2026, 12, 31))
        await store.waitForLoads()
        XCTAssertGreaterThan(store.revision, before)
    }

    /// The months the user is looking at load first and show as soon as each lands; then the padding,
    /// then the year band.
    func testVisibleMonthsLoadFirstAndShowEarly() async {
        let source = StubSource(calendars: calendars, events: sampleEvents())
        let store = CalendarStore(source: source, indexer: indexer, prefs: prefs)
        var revisionAtFetch: [Int] = []
        source.onFetch = { [unowned store] _ in revisionAtFetch.append(store.revision) }

        store.ensureLoaded(days: day(2026, 12, 1)...day(2026, 12, 31))  // visible Dec, padding Oct, Nov, Jan
        store.ensureYearLoaded(2026)                                    // the band adds Jan–Sep 2026
        await store.waitForLoads()

        XCTAssertEqual(source.requests.count, 13, "each month once")
        XCTAssertEqual(source.requests.first, month(2026, 12), "the visible month first")
        XCTAssertEqual(Set(source.requests[1...3]), [month(2026, 11), month(2027, 1), month(2026, 10)],
                       "then the padding")
        XCTAssertEqual(Set(source.requests[4...]), Set((1...9).map { month(2026, $0) }), "then the year band")
        XCTAssertGreaterThan(revisionAtFetch[1], revisionAtFetch[0], "Dec shows before the rest is fetched")
        XCTAssertEqual(revisionAtFetch, revisionAtFetch.sorted())
        XCTAssertEqual(store.dayEvents(day(2026, 12, 9)).timed.count, 3)
    }

    /// Scrolling while a long load drains: the newly visible month jumps the queue.
    func testNewlyVisibleMonthJumpsTheQueue() async {
        let source = StubSource(calendars: calendars, events: sampleEvents())
        let store = CalendarStore(source: source, indexer: indexer, prefs: prefs)
        var asked = false
        source.onFetch = { [unowned store] _ in
            guard !asked else { return }
            asked = true
            store.ensureLoaded(days: self.day(2026, 6, 1)...self.day(2026, 6, 30))  // June becomes visible
        }
        store.ensureLoaded(days: day(2026, 12, 1)...day(2026, 12, 31))
        store.ensureYearLoaded(2026)
        await store.waitForLoads()

        XCTAssertEqual(source.requests.count, 13)
        XCTAssertEqual(source.requests[0], month(2026, 12))
        XCTAssertEqual(source.requests[1], month(2026, 6), "June was asked for during Dec's fetch")
    }

    /// Access turned on in System Settings while the app runs: the source reports the change, the store
    /// loads the calendars and every month a view asked for, each once.
    func testAccessGrantedLaterLoadsCalendarsAndWantedMonths() async {
        let source = StubSource(access: .denied, calendars: calendars, events: sampleEvents())
        let store = CalendarStore(source: source, indexer: indexer, prefs: prefs)
        store.ensureLoaded(days: day(2026, 12, 1)...day(2026, 12, 31))
        store.ensureYearLoaded(2026)
        await store.waitForLoads()
        XCTAssertTrue(source.requests.isEmpty)
        XCTAssertTrue(store.calendars.isEmpty)

        source.access = .granted
        source.onChange?()
        await store.waitForLoads()

        XCTAssertEqual(store.access, .granted)
        XCTAssertEqual(store.calendars.map(\.id), calendars.map(\.id))
        XCTAssertEqual(source.requests.count, 13, "Jan 2026 … Jan 2027, each once")
        XCTAssertEqual(Set(source.requests).count, 13)
        XCTAssertEqual(source.requests.first, month(2026, 12), "the visible month first")
        XCTAssertEqual(store.dayEvents(day(2026, 12, 9)).timed.map(\.id), ["standup", "review", "gym"])

        // Asking again changes nothing.
        store.ensureLoaded(days: day(2026, 12, 1)...day(2026, 12, 31))
        store.ensureYearLoaded(2026)
        await store.waitForLoads()
        XCTAssertEqual(source.requests.count, 13)

        // Access withdrawn again: everything goes, nothing is fetched.
        source.access = .denied
        source.onChange?()
        await store.waitForLoads()
        XCTAssertTrue(store.calendars.isEmpty)
        XCTAssertTrue(store.dayEvents(day(2026, 12, 9)).timed.isEmpty)
        XCTAssertEqual(source.requests.count, 13)
    }

    /// A source change in the middle of a load: the in-flight month is refetched, nothing is lost or doubled.
    func testChangeDuringLoadRequeuesInFlightMonth() async {
        let source = StubSource(calendars: calendars, events: sampleEvents())
        let store = CalendarStore(source: source, indexer: indexer, prefs: prefs)
        var fired = false
        source.onFetch = { _ in
            guard !fired else { return }
            fired = true
            source.onChange?()  // EventKit syncs while Dec is in flight
        }
        store.ensureLoaded(days: day(2026, 12, 1)...day(2026, 12, 31))
        await store.waitForLoads()

        XCTAssertEqual(Set(source.requests), [month(2026, 10), month(2026, 11), month(2026, 12), month(2027, 1)])
        XCTAssertEqual(source.requests.filter { $0 == month(2026, 12) }.count, 2, "the stale Dec fetch is redone")
        XCTAssertEqual(source.requests.count, 5)
        XCTAssertEqual(store.dayEvents(day(2026, 12, 9)).timed.count, 3)
    }

    func testAccessWatcherReportsOnlyChanges() {
        var watcher = AccessWatcher(.notDetermined)
        XCTAssertFalse(watcher.update(.notDetermined))
        XCTAssertTrue(watcher.update(.granted))
        XCTAssertFalse(watcher.update(.granted), "becoming active again with the same access does nothing")
        XCTAssertTrue(watcher.update(.denied))
        XCTAssertEqual(watcher.last, .denied)
    }

    func testYearLoadFetchesTwelveMonths() async {
        let source = StubSource(calendars: calendars, events: sampleEvents())
        let store = CalendarStore(source: source, indexer: indexer, prefs: prefs)
        store.ensureYearLoaded(2026)
        store.ensureYearLoaded(2026)
        await store.waitForLoads()
        XCTAssertEqual(source.requests.count, 12)
        XCTAssertEqual(Set(source.requests.map(\.lowerBound)), Set((1...12).map { date(2026, $0, 1) }))
    }

    func testBusyHoursCountsOverlapsOnceAndSkipsHidden() async {
        let source = StubSource(calendars: calendars, events: [
            event("a", "work", date(2026, 12, 9, 9), date(2026, 12, 9, 11)),       // 9–11
            event("b", "work", date(2026, 12, 9, 10), date(2026, 12, 9, 12)),      // overlaps: union 9–12
            event("c", "personal", date(2026, 12, 9, 18), date(2026, 12, 9, 19)),  // +1
            event("night", "personal", date(2026, 12, 9, 23), date(2026, 12, 10, 1)),  // +1 here, +1 next day
            event("trip", "personal", date(2026, 12, 9), date(2026, 12, 10), allDay: true),  // not timed
        ])
        let store = CalendarStore(source: source, indexer: indexer, prefs: prefs)
        store.ensureLoaded(days: day(2026, 12, 1)...day(2026, 12, 31))
        await store.waitForLoads()

        XCTAssertEqual(store.busyHours(day(2026, 12, 9)), 5, accuracy: 0.001)
        XCTAssertEqual(store.busyHours(day(2026, 12, 10)), 1, accuracy: 0.001)
        XCTAssertEqual(store.busyHours(day(2026, 12, 11)), 0)
        store.setCalendar("work", hidden: true)
        XCTAssertEqual(store.busyHours(day(2026, 12, 9)), 2, accuracy: 0.001)
    }

    func testAllDayColorIsFirstVisibleAllDayEvent() async {
        let source = StubSource(calendars: calendars, events: [
            event("b-trip", "personal", date(2026, 12, 9), date(2026, 12, 12), allDay: true, title: "Trip to Da Nang"),
            event("a-conf", "work", date(2026, 12, 9), date(2026, 12, 10), allDay: true, title: "Conference"),
            event("standup", "work", date(2026, 12, 8, 9, 30), date(2026, 12, 8, 9, 45)),
        ])
        let store = CalendarStore(source: source, indexer: indexer, prefs: prefs)
        store.ensureLoaded(days: day(2026, 12, 1)...day(2026, 12, 31))
        await store.waitForLoads()

        XCTAssertEqual(store.allDayColor(day(2026, 12, 9)), calendars[0].color, "same start: by title")
        XCTAssertEqual(store.allDayColor(day(2026, 12, 11)), calendars[1].color)
        XCTAssertNil(store.allDayColor(day(2026, 12, 8)))
        store.setCalendar("work", hidden: true)
        XCTAssertEqual(store.allDayColor(day(2026, 12, 9)), calendars[1].color)
    }

    func testHidingSelectedEventsCalendarClearsSelection() async {
        let source = StubSource(calendars: calendars, events: sampleEvents())
        let store = CalendarStore(source: source, indexer: indexer, prefs: prefs)
        store.ensureLoaded(days: day(2026, 12, 1)...day(2026, 12, 31))
        await store.waitForLoads()
        store.selectedEventID = "gym"
        store.setCalendar("work", hidden: true)
        XCTAssertEqual(store.selectedEventID, "gym")
        store.setCalendar("personal", hidden: true)
        XCTAssertNil(store.selectedEventID)
    }

    func testFixtureSourceIsRealisticAndDeterministic() async {
        let now = date(2026, 12, 9, 10, 30)
        let a = FixtureSource(now: now, calendar: indexer.calendar)
        let b = FixtureSource(now: now, calendar: indexer.calendar)
        XCTAssertEqual(a.access, .granted)
        XCTAssertEqual(Set(a.calendars().map(\.title)), ["Work", "Team", "Personal", "Family", "Holidays", "Football"])
        XCTAssertEqual(Set(a.calendars().map(\.sourceTitle)).count, 3)

        let dec = month(2026, 12)
        let first = await a.events(in: dec)
        let second = await b.events(in: dec)
        XCTAssertEqual(first, second)
        XCTAssertTrue((80...170).contains(first.count), "about 120 a month, got \(first.count)")
        XCTAssertEqual(Set(first.map(\.id)).count, first.count, "ids are unique")
        XCTAssertFalse(first.contains { $0.title.lowercased().hasPrefix("event") || $0.title.contains("Lorem") })
        XCTAssertFalse(EventLayout.overlapping(first).isEmpty, "has overlaps")
        XCTAssertTrue(first.contains { !$0.isAllDay && indexer.index(of: $0.start) != indexer.index(of: $0.end) },
                      "has an overnight event")
        XCTAssertTrue(first.contains { $0.isAllDay && $0.end.timeIntervalSince($0.start) > 86_400 * 1.5 },
                      "has a multi-day all-day event")
        XCTAssertTrue(first.contains { $0.url != nil })

        let far = await a.events(in: month(2027, 12))
        XCTAssertFalse(far.isEmpty, "covers 13 months ahead")
        let farPast = await a.events(in: month(2025, 11))
        XCTAssertFalse(farPast.isEmpty, "covers 13 months back")
    }

    /// On a daylight-saving day (New York, 2026-03-08 springs forward, 2026-11-01 falls back) the fixtures keep
    /// their wall-clock times: the standup is at 9:30 every weekday, the gym at 6:30.
    func testFixtureTimesHoldAcrossDaylightSaving() async {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "America/New_York")!
        let ny = DayIndexer(calendar: calendar)
        let now = calendar.date(from: DateComponents(year: 2026, month: 6, day: 15, hour: 12))!
        let source = FixtureSource(now: now, calendar: calendar)
        for (m, d) in [(3, 9), (11, 2)] {  // the Mondays after the change
            let start = calendar.date(from: DateComponents(year: 2026, month: m, day: d - 1))!
            let events = await source.events(in: start..<calendar.date(byAdding: .day, value: 2, to: start)!)
            let standup = events.first { $0.title == "Standup" && ny.index(of: $0.start) == ny.index(of: start) + 1 }
            XCTAssertNotNil(standup)
            if let standup {
                let c = calendar.dateComponents([.hour, .minute], from: standup.start)
                XCTAssertEqual([c.hour, c.minute], [9, 30], "standup after the change on \(m)/\(d)")
            }
        }
        // And on the change days themselves (Sundays): meal prep at 15:00.
        for (m, d) in [(3, 8), (11, 1)] {
            let start = calendar.date(from: DateComponents(year: 2026, month: m, day: d))!
            let events = await source.events(in: start..<calendar.date(byAdding: .day, value: 1, to: start)!)
            let prep = events.first { $0.title == "Meal prep" }
            XCTAssertNotNil(prep)
            if let prep { XCTAssertEqual(calendar.component(.hour, from: prep.start), 15, "meal prep on \(m)/\(d)") }
        }
    }

    /// A trip's flights go where the trip goes; a trip by road has none.
    func testFixtureTripFlightsMatchTheTrip() async {
        let source = FixtureSource(now: date(2026, 12, 9, 10, 30), calendar: indexer.calendar)
        let all = await source.events(in: date(2025, 11, 1)..<date(2028, 2, 1))
        let trips = all.filter { $0.id.hasPrefix("fx-trip-") }
        XCTAssertGreaterThan(trips.count, 20)
        var seen = Set<String>()
        for trip in trips {
            guard let def = FixtureTrip.all.first(where: { $0.title == trip.title }) else {
                XCTFail("unknown trip \(trip.title)"); continue
            }
            seen.insert(def.title)
            let flights = all.filter {
                $0.title.hasPrefix("Flight") && $0.start >= trip.start && $0.start < trip.end
            }
            if let airport = def.airport {
                XCTAssertEqual(flights.map(\.title), ["Flight to \(def.destination)", "Flight home"], trip.title)
                XCTAssertEqual(flights.last?.location, airport)
            } else {
                XCTAssertEqual(flights, [], "\(trip.title) is by road")
            }
        }
        XCTAssertEqual(seen.count, FixtureTrip.all.count, "every trip shows up")
    }

    func testMeetingLinkFindsKnownHostsOnly() {
        XCTAssertEqual(MeetingLink.find(in: "Join: https://meet.google.com/abc-defg-hij thanks")?.absoluteString,
                       "https://meet.google.com/abc-defg-hij")
        XCTAssertEqual(MeetingLink.find(in: "https://example.com/x then https://us02web.zoom.us/j/123?pwd=x")?.host,
                       "us02web.zoom.us")
        XCTAssertNotNil(MeetingLink.find(in: "<https://teams.microsoft.com/l/meetup-join/19%3a>"))
        XCTAssertNil(MeetingLink.find(in: "https://example.com/zoom.us"))
        XCTAssertNil(MeetingLink.find(in: nil))
    }
}
