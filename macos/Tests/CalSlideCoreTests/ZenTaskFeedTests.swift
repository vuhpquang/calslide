import XCTest
@testable import CalSlideCore

final class ZenTaskFeedTests: XCTestCase {
    private func json(version: Int = 1, extra: String = "") -> Data {
        Data("""
        {"version":\(version),"generatedAt":1764460800000,
         "lists":[{"id":"inbox","name":"Inbox","color":"#5B5FE9"},{"id":"nocolor","name":"Plain"}],
         "items":[
          {"id":"t_abc@1764460800000","taskId":"t_abc","listId":"inbox","title":"Pay rent",
           "start":1764460800000,"end":1764462600000,"allDay":false,"done":false},
          {"id":"t_day","taskId":"t_day","listId":"nocolor","title":"Trip","start":1764547200000,
           "end":1764720000000,"allDay":true,"done":true}\(extra)
         ]}
        """.utf8)
    }

    func testDecodesAValidFeed() throws {
        let feed = try XCTUnwrap(ZenTaskFeed.decode(json()))
        XCTAssertEqual(feed.lists.count, 2)
        XCTAssertEqual(feed.items.count, 2)
        XCTAssertEqual(feed.items[0].taskId, "t_abc")
        XCTAssertTrue(feed.items[1].allDay)
        XCTAssertTrue(feed.items[1].done)
    }

    func testGarbageAndWrongVersionAreNil() {
        XCTAssertNil(ZenTaskFeed.decode(Data("nope".utf8)))
        XCTAssertNil(ZenTaskFeed.decode(Data()))
        XCTAssertNil(ZenTaskFeed.decode(Data("{\"version\":1,\"lists\":[".utf8)), "half-written")
        XCTAssertNil(ZenTaskFeed.decode(json(version: 2)))
        XCTAssertNil(ZenTaskFeed.decode(json(version: 0)))
    }

    func testUnknownFieldsAreIgnored() throws {
        let data = Data("""
        {"version":1,"future":true,"lists":[{"id":"a","name":"A","icon":"x"}],"items":[]}
        """.utf8)
        XCTAssertEqual(try XCTUnwrap(ZenTaskFeed.decode(data)).lists.count, 1)
    }

    func testMissingColorIsNilAndNeutral() throws {
        let feed = try XCTUnwrap(ZenTaskFeed.decode(json()))
        XCTAssertNil(feed.lists[1].color)
        let cals = feed.calendars()
        XCTAssertEqual(cals[1].color, ZenTaskFeed.neutral)
        XCTAssertEqual(cals[0].color.r, Double(0x5B) / 255, accuracy: 1e-9)
    }

    func testCalendarsAreGroupedUnderZenTask() throws {
        let cals = try XCTUnwrap(ZenTaskFeed.decode(json())).calendars()
        XCTAssertEqual(cals.map(\.id), ["zentask:inbox", "zentask:nocolor"])
        XCTAssertEqual(cals.map(\.title), ["Inbox", "Plain"])
        XCTAssertTrue(cals.allSatisfy { $0.sourceTitle == "ZenTask" && $0.sourceID == "zentask" })
    }

    func testEventsMapIdsUrlsAndDone() throws {
        let feed = try XCTUnwrap(ZenTaskFeed.decode(json()))
        let all = Date(timeIntervalSince1970: 0)..<Date(timeIntervalSince1970: 4_000_000_000)
        let events = feed.events(in: all)
        XCTAssertEqual(events.map(\.id), ["t_abc@1764460800000", "t_day"])
        XCTAssertEqual(events[0].calendarID, "zentask:inbox")
        XCTAssertEqual(events[0].url?.absoluteString, "zentask://task/t_abc")
        XCTAssertFalse(events[0].isDone)
        XCTAssertFalse(events[0].isAllDay)
        XCTAssertTrue(events[1].isDone)
        XCTAssertTrue(events[1].isAllDay)
        XCTAssertEqual(events[0].start.timeIntervalSince1970, 1_764_460_800, accuracy: 0.001)
    }

    func testEventsOverlapFilter() throws {
        let feed = try XCTUnwrap(ZenTaskFeed.decode(json()))
        let t = 1_764_460_800.0
        XCTAssertEqual(feed.events(in: Date(timeIntervalSince1970: t - 100)..<Date(timeIntervalSince1970: t + 1)).count, 1)
        XCTAssertEqual(feed.events(in: Date(timeIntervalSince1970: t + 1800)..<Date(timeIntervalSince1970: t + 3000)).count, 0,
                       "starts at the item's end: no overlap")
        XCTAssertEqual(feed.events(in: Date(timeIntervalSince1970: 0)..<Date(timeIntervalSince1970: t - 1)).count, 0)
    }

    func testZeroLengthItemCountsWhenStartInside() throws {
        let data = Data("""
        {"version":1,"lists":[],"items":[{"id":"z","taskId":"z","listId":"x","title":"Z","start":5000,"end":5000}]}
        """.utf8)
        let feed = try XCTUnwrap(ZenTaskFeed.decode(data))
        XCTAssertEqual(feed.events(in: Date(timeIntervalSince1970: 0)..<Date(timeIntervalSince1970: 10)).count, 1)
        XCTAssertEqual(feed.events(in: Date(timeIntervalSince1970: 6)..<Date(timeIntervalSince1970: 10)).count, 0)
    }

    func testDefaultURLs() {
        let home = URL(fileURLWithPath: "/Users/x")
        XCTAssertEqual(ZenTaskFeed.defaultURL(dev: false, home: home).path,
                       "/Users/x/Library/Application Support/ZenTask/calendar-feed.json")
        XCTAssertEqual(ZenTaskFeed.defaultURL(dev: true, home: home).path,
                       "/Users/x/Library/Application Support/ZenTask-dev/calendar-feed.json")
    }

    func testTaskURLEncodesTheIdAsOnePathSegment() {
        XCTAssertEqual(ZenTaskFeed.taskURL("t_abc")?.absoluteString, "zentask://task/t_abc")
        XCTAssertEqual(ZenTaskFeed.taskURL("a b")?.absoluteString, "zentask://task/a%20b")
        XCTAssertEqual(ZenTaskFeed.taskURL("a/b?c#d")?.absoluteString, "zentask://task/a%2Fb%3Fc%23d")
        XCTAssertEqual(ZenTaskFeed.taskURL("tâche")?.absoluteString, "zentask://task/t%C3%A2che")
        XCTAssertNotNil(ZenTaskFeed.taskURL(""))
    }
}
