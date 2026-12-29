import XCTest
@testable import CalSlideCore

private struct SeededRNG: RandomNumberGenerator {
    var state: UInt64
    mutating func next() -> UInt64 {
        state &+= 0x9E37_79B9_7F4A_7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
        z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
        return z ^ (z >> 31)
    }
}

final class PerfTests: XCTestCase {
    func testYearOfEventsLaysOutWithinBudget() {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = TimeZone(identifier: "Europe/Berlin")!
        let ix = DayIndexer(calendar: cal)
        let first = ix.index(of: cal.date(from: DateComponents(year: 2026, month: 1, day: 1))!)
        let days = first...(first + 365)
        var rng = SeededRNG(state: 42)
        var events: [CalEvent] = []
        for i in 0..<3000 {
            let day = first + Int.random(in: 0...365, using: &rng)
            let startMin = Int.random(in: 0..<(23 * 60), using: &rng)
            let len = Int.random(in: 15...180, using: &rng)
            let s = ix.startOfDay(day).addingTimeInterval(Double(startMin) * 60)
            events.append(CalEvent(id: "e\(i)", calendarID: "c", title: "E\(i)", start: s,
                                   end: s.addingTimeInterval(Double(len) * 60), isAllDay: false,
                                   location: nil, notes: nil, url: nil, attendees: [], calendarURL: nil))
        }
        func run() {
            let by = EventLayout.bucket(events, days: days, indexer: ix)
            var sink = 0
            for d in days {
                if let de = by[d] { sink += EventLayout.timedFrames(de, hours: 0...24, indexer: ix).count }
            }
            sink += EventLayout.overlapping(events).count
            XCTAssertGreaterThan(sink, 0)
        }
        run() // warm up
        var times: [Double] = []
        let clock = ContinuousClock()
        for _ in 0..<10 {
            let d = clock.measure(run)
            times.append(Double(d.components.attoseconds) / 1e15 + Double(d.components.seconds) * 1000)
        }
        times.sort()
        let median = (times[4] + times[5]) / 2
        _ = median
        // Timing is asserted in release only: plain `swift test` (debug, used by release.sh) must not
        // fail on a busy machine. Debug still ran the workload above and checked its results.
        #if !DEBUG
        XCTAssertLessThan(median, 2.0, "median \(median) ms, runs \(times)")
        #endif
    }
}
