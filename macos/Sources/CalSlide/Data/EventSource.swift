// Data/EventSource.swift — where events come from: EventKit in the app, fixtures in snapshots and tests.
// Sources are read-only: nothing here or behind it ever writes to a calendar.
import CalSlideCore
import Foundation

enum CalendarAccess: Sendable {
    case notDetermined
    case denied
    case granted
}

/// Remembers the last access a source reported, so a recheck (the app became active) only reports a change.
struct AccessWatcher {
    private(set) var last: CalendarAccess

    init(_ initial: CalendarAccess) { last = initial }

    /// True when `access` differs from the last one seen; remembers it either way.
    mutating func update(_ access: CalendarAccess) -> Bool {
        defer { last = access }
        return access != last
    }
}

@MainActor
protocol EventSource: AnyObject {
    var access: CalendarAccess { get }
    func requestAccess() async -> CalendarAccess
    /// Empty unless access is granted.
    func calendars() -> [CalendarInfo]
    /// Every event (occurrence) overlapping `range`, from all calendars.
    func events(in range: Range<Date>) async -> [CalEvent]
    /// Called when calendars or events changed outside the app (sync, another app, access granted).
    var onChange: (@MainActor () -> Void)? { get set }
}

enum DataSourceChoice {
    /// Fixtures when `CALSLIDE_FIXTURES=1`, a snapshot run (`CALSLIDE_SNAPSHOT`) or the bench
    /// (`CALSLIDE_BENCH`), else the real calendars; either way combined with the ZenTask feed. Fixture runs
    /// never read the real feed: they only see one named by `CALSLIDE_ZENTASK_FEED` (DEBUG).
    @MainActor
    static func make(now: Date) -> EventSource {
        let env = ProcessInfo.processInfo.environment
        if env["CALSLIDE_FIXTURES"] == "1" || env["CALSLIDE_SNAPSHOT"] != nil || env["CALSLIDE_BENCH"] != nil {
            let fixtureFeed = ZenTaskSource.overrideURL()
                ?? URL(fileURLWithPath: "/dev/null/calslide-no-zentask-feed.json")
            return CombinedSource(base: FixtureSource(now: now), zentask: ZenTaskSource(url: fixtureFeed))
        }
        return CombinedSource(base: EventKitSource(), zentask: ZenTaskSource(url: ZenTaskSource.defaultURL()))
    }
}

/// Finds a video-meeting link (Zoom, Google Meet, Teams) in free text such as notes or a location.
enum MeetingLink {
    static let hosts = ["zoom.us", "meet.google.com", "teams.microsoft.com"]

    static func find(in text: String?) -> URL? {
        guard let text, text.contains("https://") else { return nil }
        var rest = text[...]
        while let r = rest.range(of: "https://") {
            let tail = rest[r.lowerBound...]
            let end = tail.firstIndex { $0.isWhitespace || "<>\"'()[]".contains($0) } ?? tail.endIndex
            if let url = URL(string: String(tail[..<end])), let host = url.host?.lowercased(),
               hosts.contains(where: { host == $0 || host.hasSuffix("." + $0) }) {
                return url
            }
            rest = tail[r.upperBound...]
        }
        return nil
    }
}
