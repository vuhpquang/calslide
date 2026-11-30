import CalSlideCore
import Foundation
import XCTest
@testable import CalSlide

@MainActor
final class ZenTaskSourceTests: XCTestCase {
    private var suiteName = ""
    private var defaults: UserDefaults!
    private var prefs: Prefs!
    private var dir: URL!
    private var feedURL: URL { dir.appendingPathComponent("calendar-feed.json") }
    private let indexer: DayIndexer = {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = TimeZone(identifier: "Asia/Ho_Chi_Minh")!
        return DayIndexer(calendar: cal)
    }()

    override func setUp() async throws {
        suiteName = "calslide.tests.zentask.\(UUID().uuidString)"
        defaults = UserDefaults(suiteName: suiteName)
        prefs = Prefs(defaults: defaults, reduceMotion: false)
        dir = FileManager.default.temporaryDirectory.appendingPathComponent("calslide-zt-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
    }

    override func tearDown() async throws {
        defaults.removePersistentDomain(forName: suiteName)
        try? FileManager.default.removeItem(at: dir)
    }

    private func ms(_ y: Int, _ m: Int, _ d: Int, _ h: Int = 0, _ min: Int = 0) -> Int64 {
        Int64(indexer.calendar.date(from: DateComponents(year: y, month: m, day: d, hour: h, minute: min))!
            .timeIntervalSince1970 * 1000)
    }

    private func feedJSON() -> String {
        """
        {"version":1,"generatedAt":1,"lists":[{"id":"inbox","name":"Inbox","color":"#5B5FE9"},
         {"id":"home","name":"Home"}],
         "items":[
          {"id":"a","taskId":"a","listId":"inbox","title":"Pay rent","start":\(ms(2026, 12, 9, 10)),"end":\(ms(2026, 12, 9, 10, 30)),"allDay":false,"done":false},
          {"id":"b","taskId":"b","listId":"inbox","title":"Trip","start":\(ms(2026, 12, 10)),"end":\(ms(2026, 12, 13)),"allDay":true,"done":false},
          {"id":"c","taskId":"c","listId":"home","title":"Late","start":\(ms(2026, 12, 9, 23)),"end":\(ms(2026, 12, 10, 1)),"allDay":false,"done":true}
         ]}
        """
    }

    private func write(_ text: String) throws { try text.write(to: feedURL, atomically: true, encoding: .utf8) }

    private func makeCombined() -> (CombinedSource, StubSource, ZenTaskSource) {
        let base = StubSource(calendars: [CalendarInfo(id: "work", title: "Work", color: RGBA(r: 0, g: 0, b: 1),
                                                       sourceID: "g", sourceTitle: "Google")],
                              events: [])
        let zen = ZenTaskSource(url: feedURL)
        zen.loadNow()
        let combined = CombinedSource(base: base, zentask: zen)
        combined.bind(prefs: prefs)
        return (combined, base, zen)
    }

    func testMissingFileMeansNoZenTaskData() {
        let (combined, _, zen) = makeCombined()
        XCTAssertFalse(zen.fileExists)
        XCTAssertNil(zen.feed)
        XCTAssertEqual(combined.calendars().map(\.id), ["work"])
    }

    func testGarbageHalfWrittenAndVersionTwoAreIgnored() throws {
        for text in ["not json", "{\"version\":1,\"lists\":[", "{\"version\":2,\"lists\":[],\"items\":[]}", ""] {
            try write(text)
            let (combined, _, zen) = makeCombined()
            XCTAssertTrue(zen.fileExists || text.isEmpty, text)
            XCTAssertNil(zen.feed, text)
            XCTAssertEqual(combined.calendars().map(\.id), ["work"], text)
        }
    }

    func testCombinesCalendarsAndEventsWhileOn() async throws {
        try write(feedJSON())
        let (combined, _, zen) = makeCombined()
        XCTAssertTrue(zen.fileExists)
        XCTAssertEqual(combined.calendars().map(\.id), ["work", "zentask:inbox", "zentask:home"])
        let all = indexer.startOfDay(0)..<indexer.startOfDay(40_000)
        let events = await combined.events(in: all)
        XCTAssertEqual(Set(events.map(\.id)), ["a", "b", "c"])
    }

    func testToggleOffRemovesEverythingZenTaskAndFiresOnChange() async throws {
        try write(feedJSON())
        let (combined, _, _) = makeCombined()
        var changes = 0
        combined.onChange = { changes += 1 }
        prefs.zentask = false
        try await Task.sleep(for: .milliseconds(100))
        XCTAssertGreaterThan(changes, 0)
        XCTAssertEqual(combined.calendars().map(\.id), ["work"])
        let events = await combined.events(in: indexer.startOfDay(0)..<indexer.startOfDay(40_000))
        XCTAssertEqual(events, [])
    }

    func testHiddenListDisappearsFromDaysAndBusyHours() async throws {
        try write(feedJSON())
        let (combined, _, _) = makeCombined()
        let store = CalendarStore(source: combined, indexer: indexer, prefs: prefs)
        let dec9 = indexer.index(of: indexer.calendar.date(from: DateComponents(year: 2026, month: 12, day: 9))!)
        store.ensureLoaded(days: dec9...(dec9 + 2))
        await store.waitForLoads()
        XCTAssertEqual(store.dayEvents(dec9).timed.map(\.id), ["a", "c"])
        XCTAssertEqual(store.busyHours(dec9), 0.5, accuracy: 1e-9, "the done task 'c' doesn't count")
        store.setCalendar("zentask:inbox", hidden: true)
        XCTAssertEqual(store.dayEvents(dec9).timed.map(\.id), ["c"])
        XCTAssertEqual(store.busyHours(dec9), 0, accuracy: 1e-9)
        store.setCalendar("zentask:home", hidden: true)
        XCTAssertEqual(store.dayEvents(dec9).timed, [])
        XCTAssertEqual(store.busyHours(dec9), 0)
    }

    func testDoneTasksDontColourTheYearBand() async throws {
        let json = """
        {"version":1,"lists":[{"id":"l","name":"L","color":"#112233"}],"items":[
         {"id":"d","taskId":"d","listId":"l","title":"Done","start":\(ms(2026, 12, 9)),"end":\(ms(2026, 12, 10)),"allDay":true,"done":true},
         {"id":"o","taskId":"o","listId":"l","title":"Open","start":\(ms(2026, 12, 10)),"end":\(ms(2026, 12, 11)),"allDay":true,"done":false}]}
        """
        try write(json)
        let (combined, _, _) = makeCombined()
        let store = CalendarStore(source: combined, indexer: indexer, prefs: prefs)
        let dec9 = indexer.index(of: indexer.calendar.date(from: DateComponents(year: 2026, month: 12, day: 9))!)
        store.ensureLoaded(days: dec9...(dec9 + 2))
        await store.waitForLoads()
        XCTAssertNil(store.allDayColor(dec9), "only a done task that day")
        XCTAssertNotNil(store.allDayColor(dec9 + 1))
    }

    func testMultiDayAllDayAndMidnightCrossingBucketOnEveryDay() async throws {
        try write(feedJSON())
        let (combined, _, _) = makeCombined()
        let store = CalendarStore(source: combined, indexer: indexer, prefs: prefs)
        let dec9 = indexer.index(of: indexer.calendar.date(from: DateComponents(year: 2026, month: 12, day: 9))!)
        store.ensureLoaded(days: dec9...(dec9 + 5))
        await store.waitForLoads()
        // "Trip" Dec 10–12 (end = midnight after the last day) is all-day on each of the three days only.
        for (offset, expected) in [(0, false), (1, true), (2, true), (3, true), (4, false)] {
            XCTAssertEqual(store.dayEvents(dec9 + offset).allDay.map(\.id).contains("b"), expected, "day +\(offset)")
        }
        // "Late" 23:00–01:00 shows on Dec 9 and Dec 10.
        XCTAssertTrue(store.dayEvents(dec9).timed.map(\.id).contains("c"))
        XCTAssertTrue(store.dayEvents(dec9 + 1).timed.map(\.id).contains("c"))
        XCTAssertFalse(store.dayEvents(dec9 + 2).timed.map(\.id).contains("c"))
    }

    func testReloadPicksUpAnAtomicReplace() async throws {
        try write(feedJSON())
        let zen = ZenTaskSource(url: feedURL)
        zen.loadNow()
        XCTAssertEqual(zen.feed?.items.count, 3)
        var changes = 0
        zen.onChange = { changes += 1 }
        // ZenTask writes a temp file and renames it over the feed.
        let temp = dir.appendingPathComponent("tmp.json")
        try #"{"version":1,"lists":[],"items":[]}"#.write(to: temp, atomically: false, encoding: .utf8)
        _ = try FileManager.default.replaceItemAt(feedURL, withItemAt: temp)
        await zen.reload()
        XCTAssertEqual(zen.feed?.items.count, 0)
        XCTAssertEqual(changes, 1)
        await zen.reload()
        XCTAssertEqual(changes, 1, "an unchanged file reports nothing")
    }

    func testDeletedFileDropsTheFeed() async throws {
        try write(feedJSON())
        let zen = ZenTaskSource(url: feedURL)
        zen.loadNow()
        try FileManager.default.removeItem(at: feedURL)
        await zen.reload()
        XCTAssertNil(zen.feed)
        XCTAssertFalse(zen.fileExists)
    }

    func testDetailOfATaskOpensInZenTask() throws {
        let item = try XCTUnwrap(ZenTaskFeed.decode(Data(feedJSON().utf8))).events(in: indexer.startOfDay(0)..<indexer.startOfDay(40_000))[0]
        let detail = EventDetail(event: item, calendars: [], indexer: indexer, timeString: { _ in "" })
        XCTAssertEqual(detail.taskURL?.absoluteString, "zentask://task/a")
    }

    /// Polls (on the main actor) until `condition`, up to `seconds`.
    private func wait(_ seconds: Double, _ condition: () -> Bool) async -> Bool {
        let end = Date().addingTimeInterval(seconds)
        while Date() < end {
            if condition() { return true }
            try? await Task.sleep(for: .milliseconds(50))
        }
        return condition()
    }

    func testWatchPicksUpAFileWrittenToAnExistingFolder() async throws {
        let zen = ZenTaskSource(url: feedURL, retryInterval: .milliseconds(100))
        zen.start()
        try write(feedJSON())
        let seen = await wait(3) { zen.feed?.items.count == 3 }
        XCTAssertTrue(seen, "the folder watch reloads when the file appears")
    }

    func testWatchIsRearmedWhenTheFolderIsDeletedAndRecreated() async throws {
        try write(feedJSON())
        let zen = ZenTaskSource(url: feedURL, retryInterval: .milliseconds(100))
        zen.start()
        let first = await wait(3) { zen.feed?.items.count == 3 }
        XCTAssertTrue(first)

        try FileManager.default.removeItem(at: dir)
        let gone = await wait(3) { zen.feed == nil && !zen.fileExists }
        XCTAssertTrue(gone, "a deleted folder means no data")

        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        try write(feedJSON())
        let back = await wait(3) { zen.feed?.items.count == 3 }
        XCTAssertTrue(back, "the folder came back: found by the retry")

        // And the new watch works: a rewrite inside the recreated folder is seen without any other nudge.
        try write(#"{"version":1,"lists":[],"items":[]}"#)
        let rewritten = await wait(3) { zen.feed?.items.isEmpty == true }
        XCTAssertTrue(rewritten, "the re-armed watch sees changes")
    }

    func testMissingFolderAtStartIsFoundLater() async throws {
        let missing = dir.appendingPathComponent("later")
        let url = missing.appendingPathComponent("calendar-feed.json")
        let zen = ZenTaskSource(url: url, retryInterval: .milliseconds(100))
        zen.start()
        try await Task.sleep(for: .milliseconds(250))
        XCTAssertNil(zen.feed)
        try FileManager.default.createDirectory(at: missing, withIntermediateDirectories: true)
        try feedJSON().write(to: url, atomically: true, encoding: .utf8)
        let seen = await wait(3) { zen.feed?.items.count == 3 }
        XCTAssertTrue(seen)
    }

    // MARK: 0.3.0 leftovers

    func testReloadOnlyWhenTheFeedFileChanged() async throws {
        try write(feedJSON())
        let zen = ZenTaskSource(url: feedURL)
        zen.loadNow()
        let unchanged = await zen.reloadIfChanged()
        XCTAssertFalse(unchanged, "same date and size: nothing to read")
        // Another file in the folder changing (widget.json …) is no reason to read the feed.
        try "x".write(to: dir.appendingPathComponent("widget.json"), atomically: true, encoding: .utf8)
        let afterOther = await zen.reloadIfChanged()
        XCTAssertFalse(afterOther)
        // The feed itself changing (here: different size) is.
        try write(feedJSON().replacingOccurrences(of: "Pay rent", with: "Pay the rent"))
        let afterFeed = await zen.reloadIfChanged()
        XCTAssertTrue(afterFeed)
        XCTAssertEqual(zen.feed?.items.first?.title, "Pay the rent")
    }

    func testFeedChangeSwapsOnlyTheTasksAndSkipsTheBaseSource() async throws {
        try write(feedJSON())
        let (combined, base, zen) = makeCombined()
        let store = CalendarStore(source: combined, indexer: indexer, prefs: prefs)
        let dec9 = indexer.index(of: indexer.calendar.date(from: DateComponents(year: 2026, month: 12, day: 9))!)
        store.ensureLoaded(days: dec9...(dec9 + 2))
        await store.waitForLoads()
        XCTAssertEqual(store.dayEvents(dec9).timed.map(\.id), ["a", "c"])
        let fetches = base.requests.count
        let revision = store.revision
        try write(feedJSON().replacingOccurrences(of: "Pay rent", with: "Pay the rent"))
        await zen.reload()  // the feed changed: onChange → the store
        XCTAssertEqual(base.requests.count, fetches, "EventKit (the base source) was not asked again")
        XCTAssertGreaterThan(store.revision, revision)
        XCTAssertEqual(store.dayEvents(dec9).timed.first { $0.id == "a" }?.title, "Pay the rent")
        // And toggling the setting off drops the tasks the same way.
        prefs.zentask = false
        try await Task.sleep(for: .milliseconds(100))
        XCTAssertEqual(base.requests.count, fetches)
        XCTAssertEqual(store.dayEvents(dec9).timed, [])
    }
}
