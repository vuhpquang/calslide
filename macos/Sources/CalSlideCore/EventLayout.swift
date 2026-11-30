import Foundation

public struct DayEvents: Sendable {
    public let day: Int
    public let allDay: [CalEvent]
    /// Sorted: start ascending, longer first.
    public let timed: [CalEvent]
    /// The day's real span when `bucket` already knows it (saves calendar calls in `timedFrames`).
    let range: Range<Date>?

    /// `timed` is sorted here (start ascending, longer first), so lanes never depend on input order.
    public init(day: Int, allDay: [CalEvent], timed: [CalEvent]) {
        let sorted = timed.sorted {
            if $0.start != $1.start { return $0.start < $1.start }
            if $0.end != $1.end { return $0.end > $1.end }
            return $0.id < $1.id
        }
        self.init(day: day, allDay: allDay, timed: sorted, range: nil)
    }

    init(day: Int, allDay: [CalEvent], timed: [CalEvent], range: Range<Date>?) {
        self.day = day
        self.allDay = allDay
        self.timed = timed
        self.range = range
    }
}

public struct TimedFrame: Equatable, Sendable {
    public let eventID: String
    /// 0…1 of the hour range, clipped.
    public let top: Double
    public let bottom: Double
    public let lane: Int
    public let laneCount: Int

    public init(eventID: String, top: Double, bottom: Double, lane: Int, laneCount: Int) {
        self.eventID = eventID
        self.top = top
        self.bottom = bottom
        self.lane = lane
        self.laneCount = laneCount
    }
}

public struct AllDayBar: Equatable, Sendable {
    public let eventID: String
    public let firstDay: Int
    public let lastDay: Int
    public let row: Int

    public init(eventID: String, firstDay: Int, lastDay: Int, row: Int) {
        self.eventID = eventID
        self.firstDay = firstDay
        self.lastDay = lastDay
        self.row = row
    }
}

public enum EventLayout {
    /// Last instant that counts as part of an event (end is exclusive; zero-length = its start).
    private static func lastInstant(start: Date, end: Date) -> Date {
        end > start ? end.addingTimeInterval(-1) : start
    }

    public static func bucket(_ events: [CalEvent], days: ClosedRange<Int>, indexer: DayIndexer) -> [Int: DayEvents] {
        // Day starts for the range (+ the end of the last day); events are located by binary search.
        let count = days.count
        var starts: [Date] = []
        starts.reserveCapacity(count + 1)
        for d in days.lowerBound...(days.upperBound + 1) { starts.append(indexer.startOfDay(d)) }

        /// Offset of the day containing `t` within `days`, or nil when before the range; clamped after it.
        func offset(_ t: Date) -> Int? {
            if t < starts[0] { return nil }
            var lo = 0, hi = count  // starts[lo] <= t, answer in lo...hi-1
            while hi - lo > 1 {
                let mid = (lo + hi) / 2
                if starts[mid] <= t { lo = mid } else { hi = mid }
            }
            return lo
        }

        var allDay = [[CalEvent]](repeating: [], count: count)
        var timed = [[CalEvent]](repeating: [], count: count)
        // Sort once (start asc, longer first) so every day's list comes out ordered.
        struct Key { let start: Double; let end: Double; let index: Int }
        var keys = events.indices.map {
            Key(start: events[$0].start.timeIntervalSinceReferenceDate,
                end: events[$0].end.timeIntervalSinceReferenceDate, index: $0)
        }
        keys.sort {
            if $0.start != $1.start { return $0.start < $1.start }
            if $0.end != $1.end { return $0.end > $1.end }
            return events[$0.index].id < events[$1.index].id
        }
        for key in keys {
            let i = key.index
            let startDate = events[i].start
            if startDate >= starts[count] { continue }  // starts after the range
            let last = lastInstant(start: startDate, end: events[i].end)
            if last < starts[0] { continue }  // ends before the range
            let first = offset(startDate) ?? 0
            let lastOff = min(offset(last) ?? 0, count - 1)
            if lastOff < first { continue }
            let isAllDay = events[i].isAllDay
            for o in first...lastOff {
                if isAllDay { allDay[o].append(events[i]) } else { timed[o].append(events[i]) }
            }
        }
        var result: [Int: DayEvents] = [:]
        for o in 0..<count where !allDay[o].isEmpty || !timed[o].isEmpty {
            result[days.lowerBound + o] = DayEvents(
                day: days.lowerBound + o,
                allDay: allDay[o],
                timed: timed[o],
                range: starts[o]..<starts[o + 1])
        }
        return result
    }

    /// Time-slot frames for `day`. `minSpan` (a fraction of the hour range, default 0) is the shortest height a
    /// block is *drawn* at: lanes and clusters are assigned on `max(end, start + minSpan)`, so items shorter
    /// than the drawn minimum that sit close together get separate lanes instead of painting over each other.
    /// `top` / `bottom` stay the real extent.
    public static func timedFrames(_ day: DayEvents, hours: ClosedRange<Int>, indexer: DayIndexer,
                                   minSpan: Double = 0) -> [TimedFrame] {
        let full = day.range ?? indexer.dayRange(day.day)
        let cal = indexer.calendar
        func boundary(_ hour: Int) -> Date {
            if hour <= 0 { return full.lowerBound }
            if hour >= 24 { return full.upperBound }
            return cal.date(bySettingHour: hour, minute: 0, second: 0, of: full.lowerBound) ?? full.lowerBound
        }
        let rangeStart = boundary(hours.lowerBound)
        let rangeEnd = boundary(hours.upperBound)
        let span = rangeEnd.timeIntervalSince(rangeStart)
        guard span > 0 else { return [] }

        struct Visible { let id: String; let start: Double; let end: Double; let laneEnd: Double }
        var visible: [Visible] = []
        for i in day.timed.indices {  // already sorted: start asc, longer first
            let eStart = day.timed[i].start, eEnd = day.timed[i].end
            let s = eStart.timeIntervalSince(rangeStart) / span
            let en = max(eEnd, eStart).timeIntervalSince(rangeStart) / span
            if s >= 1 { continue }                                   // wholly after the range
            if eEnd > eStart ? en <= 0 : s < 0 { continue }        // wholly before it
            let top = min(max(s, 0), 1), bottom = min(max(en, 0), 1)
            visible.append(Visible(id: day.timed[i].id, start: top, end: bottom, laneEnd: max(bottom, top + minSpan)))
        }

        var frames: [TimedFrame] = []
        frames.reserveCapacity(visible.count)
        var laneEnds: [Double] = []
        var clusterStart = 0
        var clusterEnd = -Double.infinity
        var lanes: [Int] = []

        func flushCluster(upTo index: Int) {
            guard clusterStart < index else { return }
            let n = laneEnds.count
            for i in clusterStart..<index {
                frames.append(TimedFrame(eventID: visible[i].id, top: visible[i].start,
                                         bottom: visible[i].end, lane: lanes[i - clusterStart], laneCount: n))
            }
        }

        for (i, v) in visible.enumerated() {
            if v.start >= clusterEnd {  // touching ends a cluster: end is exclusive
                flushCluster(upTo: i)
                clusterStart = i
                laneEnds.removeAll(keepingCapacity: true)
                lanes.removeAll(keepingCapacity: true)
                clusterEnd = -Double.infinity
            }
            if let free = laneEnds.firstIndex(where: { $0 <= v.start }) {
                laneEnds[free] = v.laneEnd
                lanes.append(free)
            } else {
                laneEnds.append(v.laneEnd)
                lanes.append(laneEnds.count - 1)
            }
            clusterEnd = max(clusterEnd, v.laneEnd)
        }
        flushCluster(upTo: visible.count)
        return frames
    }

    /// Ids of timed events that overlap another timed event. Touching (end == start) is not an overlap;
    /// zero-length events are ignored.
    public static func overlapping(_ events: [CalEvent]) -> Set<String> {
        struct Key { let start: Double; let end: Double; let index: Int }
        var keys: [Key] = []
        keys.reserveCapacity(events.count)
        for i in events.indices where !events[i].isAllDay && events[i].end > events[i].start {
            keys.append(Key(start: events[i].start.timeIntervalSinceReferenceDate,
                            end: events[i].end.timeIntervalSinceReferenceDate, index: i))
        }
        keys.sort { $0.start < $1.start }  // ties don't matter for the sweep
        var flagged = [Bool](repeating: false, count: events.count)
        var maxEnd = -Double.infinity
        for (i, k) in keys.enumerated() {
            if maxEnd > k.start { flagged[k.index] = true }
            if i + 1 < keys.count, keys[i + 1].start < k.end { flagged[k.index] = true }
            maxEnd = max(maxEnd, k.end)
        }
        var result = Set<String>()
        for (i, f) in flagged.enumerated() where f { result.insert(events[i].id) }
        return result
    }

    public static func allDayRows(_ events: [CalEvent], visible: ClosedRange<Int>, indexer: DayIndexer) -> [AllDayBar] {
        struct Span { let id: String; let first: Int; let last: Int }
        var spans: [Span] = []
        for e in events where e.isAllDay {
            let first = indexer.index(of: e.start)
            let last = max(first, indexer.index(of: lastInstant(start: e.start, end: e.end)))
            if last < visible.lowerBound || first > visible.upperBound { continue }
            spans.append(Span(id: e.id, first: first, last: last))
        }
        spans.sort {
            if $0.first != $1.first { return $0.first < $1.first }
            if $0.last != $1.last { return $0.last > $1.last }
            return $0.id < $1.id
        }
        var rowEnds: [Int] = []  // last clipped day used by each row
        var bars: [AllDayBar] = []
        for s in spans {
            let first = max(s.first, visible.lowerBound)
            let last = min(s.last, visible.upperBound)
            let row: Int
            if let free = rowEnds.firstIndex(where: { $0 < first }) {
                rowEnds[free] = last
                row = free
            } else {
                rowEnds.append(last)
                row = rowEnds.count - 1
            }
            bars.append(AllDayBar(eventID: s.id, firstDay: first, lastDay: last, row: row))
        }
        return bars
    }
}
