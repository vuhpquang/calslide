import CalSlideCore
import Foundation
import XCTest
@testable import CalSlide

@MainActor
final class TilesLaneTests: XCTestCase {
    /// Two touching 30-minute events in Tiles with time slots: at a small hour height they get separate lanes
    /// (the drawn 16 pt block of the first would cover the second), at a large one they share a lane.
    func testTilesLaneShortItemsByDrawnHeight() async throws {
        let suite = "calslide.tests.tileslane.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suite)!
        defer { defaults.removePersistentDomain(forName: suite) }
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = TimeZone(identifier: "Asia/Ho_Chi_Minh")!
        func date(_ h: Int, _ m: Int) -> Date { cal.date(from: DateComponents(year: 2026, month: 12, day: 9, hour: h, minute: m))! }
        func ev(_ id: String, _ s: Date, _ e: Date) -> CalEvent {
            CalEvent(id: id, calendarID: "c", title: id, start: s, end: e, isAllDay: false, location: nil, notes: nil,
                     url: nil, attendees: [], calendarURL: nil)
        }
        let source = StubSource(calendars: [CalendarInfo(id: "c", title: "C", color: RGBA(r: 0, g: 0, b: 1),
                                                         sourceID: "s", sourceTitle: "S")],
                                events: [ev("a", date(9, 0), date(9, 30)), ev("b", date(9, 30), date(9, 45))])
        let env = AppEnvironment(source: source, defaults: defaults, calendar: cal, reduceMotion: false,
                                 clock: { date(10, 0) })
        env.prefs.timeSlots = true
        env.prefs.hourRange = HourRange(start: 6, end: 12)
        env.timeline.setView(.tiles)
        env.timeline.span = TimeSpan.month(containing: env.timeline.today, indexer: env.indexer)
        let data = TimelineData(model: env.timeline, store: env.store, prefs: env.prefs)
        let text = TextCache()
        env.store.ensureLoaded(days: env.timeline.today...env.timeline.today)
        await env.store.waitForLoads()
        let today = env.timeline.today

        // 910 × 900: tiles 130 wide (full detail), an hour about 20 pt: the first item is drawn at its 16 pt minimum.
        let small = data.tilesFrame(size: CGSize(width: 910, height: 900), text: text)
        let smallFrames = small.days[today]!.frames
        XCTAssertEqual(smallFrames["a"]?.laneCount, 2)
        XCTAssertNotEqual(smallFrames["a"]?.lane, smallFrames["b"]?.lane)

        // Big tiles: the same events, an hour tall enough that 16 pt is shorter than the first item.
        let big = data.tilesFrame(size: CGSize(width: 910, height: 5000), text: text)
        let bigFrames = big.days[today]!.frames
        XCTAssertEqual(bigFrames["a"]?.laneCount, 1)
        XCTAssertEqual(bigFrames["a"]?.lane, bigFrames["b"]?.lane)
    }
}
