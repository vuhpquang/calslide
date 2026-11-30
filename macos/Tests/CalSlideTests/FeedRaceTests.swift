import CalSlideCore
import Foundation
import XCTest
@testable import CalSlide

/// A base source whose fetch takes a while (EventKit's first fetch at launch).
@MainActor
final class SlowSource: EventSource {
    var access: CalendarAccess = .granted
    var onChange: (@MainActor () -> Void)?
    func requestAccess() async -> CalendarAccess { .granted }
    func calendars() -> [CalendarInfo] { [] }
    func events(in range: Range<Date>) async -> [CalEvent] {
        try? await Task.sleep(for: .milliseconds(300))
        return []
    }
}

/// The ZenTask feed arriving (or the setting flipping) while a month is being fetched must not leave that month
/// with the wrong tasks (the launch order: the store starts loading, then the feed is read).
@MainActor
final class FeedRaceTests: XCTestCase {
    private var cal: Calendar = {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = TimeZone(identifier: "Asia/Ho_Chi_Minh")!
        return c
    }()
    private var indexer: DayIndexer!
    private var defaults: UserDefaults!
    private var suite = ""
    private var prefs: Prefs!
    private var url: URL!

    override func setUp() async throws {
        indexer = DayIndexer(calendar: cal)
        suite = "calslide.tests.feedrace.\(UUID().uuidString)"
        defaults = UserDefaults(suiteName: suite)
        prefs = Prefs(defaults: defaults, reduceMotion: false)
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("calslide-race-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        url = dir.appendingPathComponent("calendar-feed.json")
        let start = Int64(cal.date(from: DateComponents(year: 2026, month: 12, day: 9, hour: 10))!.timeIntervalSince1970 * 1000)
        try """
        {"version":1,"generatedAt":1,"lists":[{"id":"inbox","name":"Inbox","color":"#5B5FE9"}],
         "items":[{"id":"a","taskId":"a","listId":"inbox","title":"Pay rent","start":\(start),"end":\(start + 1_800_000),"allDay":false,"done":false}]}
        """.write(to: url, atomically: true, encoding: .utf8)
    }

    override func tearDown() async throws {
        defaults.removePersistentDomain(forName: suite)
        try? FileManager.default.removeItem(at: url.deletingLastPathComponent())
    }

    private var dec9: Int { indexer.index(of: cal.date(from: DateComponents(year: 2026, month: 12, day: 9))!) }

    func testLaunchOrderKeepsTheTasksOfTheFirstMonth() async throws {
        // Same order as AppEnvironment.shared: store + first ensureLoaded, then zenTask.start().
        let zen = ZenTaskSource(url: url)
        let combined = CombinedSource(base: SlowSource(), zentask: zen)
        combined.bind(prefs: prefs)
        let store = CalendarStore(source: combined, indexer: indexer, prefs: prefs)
        store.ensureLoaded(days: dec9...dec9)
        zen.start()
        try await Task.sleep(for: .milliseconds(100))
        XCTAssertNotNil(zen.feed, "the feed was read while the base fetch is still running")
        await store.waitForLoads()
        XCTAssertEqual(store.dayEvents(dec9).timed.map(\.id), ["a"], "the first month shows the task")
    }

    func testTogglingTheSettingDuringAFetchIsHonouredWhenItLands() async throws {
        let zen = ZenTaskSource(url: url)
        zen.loadNow()
        let combined = CombinedSource(base: SlowSource(), zentask: zen)
        combined.bind(prefs: prefs)
        let store = CalendarStore(source: combined, indexer: indexer, prefs: prefs)
        store.ensureLoaded(days: dec9...dec9)
        try await Task.sleep(for: .milliseconds(50))
        prefs.zentask = false  // off while the month is in flight
        await store.waitForLoads()
        XCTAssertEqual(store.dayEvents(dec9).timed, [], "no tasks while the setting is off")
        prefs.zentask = true
        try await Task.sleep(for: .milliseconds(100))
        XCTAssertEqual(store.dayEvents(dec9).timed.map(\.id), ["a"])
    }
}
