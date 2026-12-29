// Data/FixtureSource.swift — a believable, made-up week-in-week-out calendar for snapshots, the README,
// the portfolio and tests. Deterministic: every day is generated from its own day index, so the same
// date always gets the same events whatever `now` is; `now` only decides which 27 months exist.
import CalSlideCore
import Foundation

@MainActor
final class FixtureSource: EventSource {
    let access: CalendarAccess = .granted
    var onChange: (@MainActor () -> Void)?

    private let calendarList: [CalendarInfo]
    private let all: [CalEvent]

    init(now: Date, calendar: Calendar = .current) {
        calendarList = Self.calendarInfos
        all = Generator(now: now, indexer: DayIndexer(calendar: calendar)).events()
    }

    func requestAccess() async -> CalendarAccess { .granted }

    func calendars() -> [CalendarInfo] { calendarList }

    func events(in range: Range<Date>) async -> [CalEvent] {
        all.filter { e in
            e.end > e.start ? (e.start < range.upperBound && e.end > range.lowerBound) : range.contains(e.start)
        }
    }

    // MARK: Calendars

    private static func hex(_ v: UInt32) -> RGBA {
        RGBA(r: Double((v >> 16) & 0xFF) / 255, g: Double((v >> 8) & 0xFF) / 255, b: Double(v & 0xFF) / 255)
    }

    static let calendarInfos: [CalendarInfo] = [
        CalendarInfo(id: "fx-work", title: "Work", color: hex(0x2F7DF6), sourceID: "fx-google", sourceTitle: "Google"),
        CalendarInfo(id: "fx-team", title: "Team", color: hex(0x8E5CD9), sourceID: "fx-google", sourceTitle: "Google"),
        CalendarInfo(id: "fx-personal", title: "Personal", color: hex(0xE07B1F), sourceID: "fx-icloud", sourceTitle: "iCloud"),
        CalendarInfo(id: "fx-family", title: "Family", color: hex(0x2F9D55), sourceID: "fx-icloud", sourceTitle: "iCloud"),
        CalendarInfo(id: "fx-holidays", title: "Holidays", color: hex(0xE5484D), sourceID: "fx-subs",
                     sourceTitle: "Subscriptions"),
        CalendarInfo(id: "fx-football", title: "Football", color: hex(0x8C6A4F), sourceID: "fx-subs",
                     sourceTitle: "Subscriptions"),
    ]
}

/// The second-Friday family trip: where it goes and, when it flies there, the airport home is from.
struct FixtureTrip: Equatable {
    let title: String
    let destination: String
    /// nil: a drive or a bus (no flights).
    let airport: String?
    let flightMinutes: Int

    static let all: [FixtureTrip] = [
        FixtureTrip(title: "Trip to Da Nang", destination: "Da Nang", airport: "Da Nang International Airport",
                    flightMinutes: 80),
        FixtureTrip(title: "Weekend in Vung Tau", destination: "Vung Tau", airport: nil, flightMinutes: 0),
        FixtureTrip(title: "Trip to Phu Quoc", destination: "Phu Quoc", airport: "Phu Quoc International Airport",
                    flightMinutes: 60),
        FixtureTrip(title: "Camping in Da Lat", destination: "Da Lat", airport: nil, flightMinutes: 0),
    ]
}

/// SplitMix64: tiny, fast, and the same on every machine.
private struct SeededRandom {
    private var state: UInt64
    init(seed: UInt64) { state = seed &+ 0x9E37_79B9_7F4A_7C15 }

    mutating func next() -> UInt64 {
        state &+= 0x9E37_79B9_7F4A_7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
        z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
        return z ^ (z >> 31)
    }

    mutating func chance(_ p: Double) -> Bool { Double(next() % 10_000) / 10_000 < p }
    mutating func pick<T>(_ items: [T]) -> T { items[Int(next() % UInt64(items.count))] }
}

private struct Generator {
    let now: Date
    let indexer: DayIndexer
    private var out: [CalEvent] = []

    init(now: Date, indexer: DayIndexer) {
        self.now = now
        self.indexer = indexer
    }

    private static let meet = URL(string: "https://meet.google.com/ksv-tqzr-pwe")!
    private static let reviewMeet = URL(string: "https://meet.google.com/dzr-hnbc-mqa")!
    private static let zoom = URL(string: "https://zoom.us/j/93812345678")!
    private static let team = ["Minh Tran", "Linh Nguyen", "Bao Pham", "Trang Le"]

    private struct Extra {
        let title: String
        let location: String?
        let url: URL?
        let attendees: [String]
    }

    private static let workExtras: [Extra] = [
        Extra(title: "Code review session", location: "Room Saigon · 12F", url: nil, attendees: ["Bao Pham"]),
        Extra(title: "Hiring interview: iOS engineer", location: "Room Hanoi · 12F", url: nil, attendees: ["Linh Nguyen"]),
        Extra(title: "Product sync", location: nil, url: meet, attendees: team),
        Extra(title: "Pairing: payments API", location: "Desk 12-04", url: nil, attendees: ["Minh Tran"]),
        Extra(title: "Release go/no-go", location: nil, url: meet, attendees: team),
        Extra(title: "Vendor demo — Fastlane CI", location: nil, url: zoom, attendees: ["Trang Le"]),
        Extra(title: "Analytics office hours", location: "Room Hue · 11F", url: nil, attendees: []),
        Extra(title: "Write quarterly OKRs", location: nil, url: nil, attendees: []),
        Extra(title: "Coffee with the data team", location: "The Workshop, 27 Ngo Duc Ke", url: nil, attendees: []),
        Extra(title: "Incident review", location: nil, url: meet, attendees: team),
    ]

    private static let extraSlots: [(hour: Int, minute: Int)] = [(10, 0), (10, 30), (13, 0), (13, 30), (15, 30), (16, 0), (16, 30)]

    // MARK: Building blocks

    /// The wall-clock time on that day: right on a daylight-saving day too (adding minutes to the start of the
    /// day would put a 9:30 standup at 10:30 after the clocks spring forward).
    private func at(_ day: Int, _ hour: Int, _ minute: Int = 0) -> Date {
        indexer.calendar.date(bySettingHour: hour, minute: minute, second: 0, of: indexer.startOfDay(day))
            ?? indexer.startOfDay(day)
    }

    private mutating func timed(_ day: Int, _ n: inout Int, _ cal: String, _ title: String,
                                _ start: (Int, Int), minutes: Int, location: String? = nil, url: URL? = nil,
                                notes: String? = nil, attendees: [String] = []) {
        let s = at(day, start.0, start.1)
        add(id: "fx-\(day)-\(n)", cal, title, s, s.addingTimeInterval(Double(minutes) * 60), allDay: false,
            location: location, url: url, notes: notes, attendees: attendees)
        n += 1
    }

    private mutating func allDay(_ id: String, _ cal: String, _ title: String, firstDay: Int, days: Int,
                                 location: String? = nil) {
        add(id: id, cal, title, indexer.startOfDay(firstDay), indexer.startOfDay(firstDay + days), allDay: true,
            location: location, url: nil, notes: nil, attendees: [])
    }

    private mutating func add(id: String, _ cal: String, _ title: String, _ start: Date, _ end: Date, allDay: Bool,
                              location: String?, url: URL?, notes: String?, attendees: [String]) {
        out.append(CalEvent(id: id, calendarID: cal, title: title, start: start, end: end, isAllDay: allDay,
                            location: location, notes: notes, url: url, attendees: attendees, calendarURL: nil))
    }

    // MARK: Generation

    func events() -> [CalEvent] {
        var g = self
        g.generate()
        return g.out.sorted { ($0.start, $0.id) < ($1.start, $1.id) }
    }

    private mutating func generate() {
        let cal = indexer.calendar
        guard let thisMonth = cal.dateInterval(of: .month, for: now)?.start,
              let first = cal.date(byAdding: .month, value: -13, to: thisMonth),
              let afterLast = cal.date(byAdding: .month, value: 14, to: thisMonth) else { return }
        let firstDay = indexer.index(of: first)
        let lastDay = indexer.index(of: afterLast) - 1
        for day in firstDay...lastDay { generateDay(day) }
        for year in cal.component(.year, from: first)...cal.component(.year, from: afterLast) {
            holidays(year, within: firstDay...lastDay)
        }
    }

    private mutating func generateDay(_ day: Int) {
        var rng = SeededRandom(seed: UInt64(bitPattern: Int64(day)) &* 0x2545_F491_4F6C_DD1D)
        let c = indexer.components(day)
        let weekday = c.weekday ?? 1  // 1 = Sunday
        let dom = c.day ?? 1
        let month = c.month ?? 1
        let evenWeek = (day / 7) % 2 == 0
        var n = 0

        switch weekday {
        case 2...6:  // Monday–Friday
            timed(day, &n, "fx-team", "Standup", (9, 30), minutes: 15, location: "Google Meet", url: Self.meet,
                  attendees: Self.team)
            switch weekday {
            case 2:
                if evenWeek {
                    timed(day, &n, "fx-team", "Sprint planning", (10, 0), minutes: 90, location: "Room Saigon · 12F",
                          url: Self.meet, notes: "Bring estimates for the calendar sync epic.", attendees: Self.team)
                } else {
                    timed(day, &n, "fx-work", "Roadmap check-in", (10, 0), minutes: 45, url: Self.meet,
                          attendees: ["Linh Nguyen"])
                }
                timed(day, &n, "fx-personal", "Gym", (6, 30), minutes: 60, location: "California Fitness, Crescent Mall")
            case 3:
                // Always overlaps: the weekly double-booking.
                timed(day, &n, "fx-team", "Design review", (14, 0), minutes: 60, location: "Room Hanoi · 12F",
                      url: Self.reviewMeet, notes: "Agenda: month tiles, detail popover, dark mode.", attendees: Self.team)
                timed(day, &n, "fx-work", "Customer call — Linh Phat Logistics", (14, 30), minutes: 45, url: Self.zoom,
                      attendees: ["Hoa Vo", "Minh Tran"])
                if rng.chance(0.5) {
                    timed(day, &n, "fx-personal", "Yoga", (19, 0), minutes: 60, location: "Zen Yoga Studio, Phu My Hung")
                }
            case 4:
                timed(day, &n, "fx-work", "1:1 with Minh", (11, 0), minutes: 30, location: "Coffee corner · 12F",
                      attendees: ["Minh Tran"])
                timed(day, &n, "fx-personal", "Gym", (6, 30), minutes: 60, location: "California Fitness, Crescent Mall")
            case 5:
                timed(day, &n, "fx-team", "Architecture sync", (15, 0), minutes: 60, url: Self.meet, attendees: Self.team)
                timed(day, &n, "fx-football", "Football training", (19, 0), minutes: 90, location: "District 7 Sports Complex")
            default:
                timed(day, &n, "fx-team", "Demo & retro", (16, 0), minutes: 60, location: "Town hall · 14F",
                      url: Self.meet, attendees: Self.team)
                timed(day, &n, "fx-personal", "Gym", (6, 30), minutes: 60, location: "California Fitness, Crescent Mall")
            }
            if weekday == 2 {
                timed(day, &n, "fx-work", "Focus time", (13, 30), minutes: 90)
            }
            let extras = rng.chance(0.25) ? 2 : (rng.chance(0.6) ? 1 : 0)
            for _ in 0..<extras {
                let e = rng.pick(Self.workExtras)
                timed(day, &n, "fx-work", e.title, rng.pick(Self.extraSlots), minutes: rng.pick([30, 45, 60]),
                      location: e.location, url: e.url, attendees: e.attendees)
            }
            if rng.chance(0.25) {
                timed(day, &n, "fx-personal", rng.pick(["Lunch with Trang", "Lunch with Bao", "Bánh mì run"]), (12, 0),
                      minutes: 60, location: rng.pick(["Pizza 4P's, Le Thanh Ton", "Bep Me In, Le Thanh Ton"]))
            }
        case 7:  // Saturday
            timed(day, &n, "fx-family", "Kids' swimming lesson", (8, 0), minutes: 60, location: "Saigon South Aquatic Center")
            if evenWeek {
                timed(day, &n, "fx-family", "Visit grandparents", (9, 30), minutes: 150, location: "Grandma's house, Thu Duc")
            } else if rng.chance(0.6) {
                timed(day, &n, "fx-personal", "Grocery run", (10, 0), minutes: 60, location: "Lotte Mart, District 7")
            }
            timed(day, &n, "fx-football", "Football · District 7 league", (16, 0), minutes: 90,
                  location: "District 7 Sports Complex")
        default:  // Sunday
            if rng.chance(0.5) {
                timed(day, &n, "fx-personal", "Brunch with friends", (10, 0), minutes: 90, location: "The Running Bean, Mac Thi Buoi")
            }
            timed(day, &n, "fx-personal", "Meal prep", (15, 0), minutes: 60)
            timed(day, &n, "fx-family", "Family dinner", (18, 30), minutes: 120, location: "Home")
        }

        // Once a month.
        if dom == 5 {
            timed(day, &n, "fx-personal", "Pay electricity bill", (8, 0), minutes: 15)
        }
        if dom == 18 {
            timed(day, &n, "fx-personal", rng.pick(["Haircut", "Car service", "Pick up dry cleaning"]), (17, 30),
                  minutes: 45, location: "Phu My Hung")
        }
        if dom == 12 && (month == 3 || month == 9 || month == 12) {
            timed(day, &n, "fx-personal", "Dentist", (17, 30), minutes: 45, location: "Nha Khoa Kim, 120 Nguyen Trai, D1")
        }
        // Third Friday: the overnight bus.
        if weekday == 6 && (15...21).contains(dom) {
            timed(day, &n, "fx-personal", "Night bus to Da Lat", (22, 30), minutes: 7 * 60, location: "Phuong Trang, Mien Dong station")
        }
        // Second Friday: a three-day family trip (all-day, Fri–Sun), with flights there and back when it flies.
        let trip = FixtureTrip.all[month % FixtureTrip.all.count]
        if weekday == 6 && (8...14).contains(dom) {
            allDay("fx-trip-\(day)", "fx-family", trip.title, firstDay: day, days: 3)
            if trip.airport != nil {
                timed(day, &n, "fx-family", "Flight to \(trip.destination)", (7, 15), minutes: trip.flightMinutes,
                      location: "Tan Son Nhat, Terminal 1")
            }
        }
        if weekday == 1 && (10...16).contains(dom), let airport = trip.airport {
            timed(day, &n, "fx-family", "Flight home", (18, 40), minutes: trip.flightMinutes, location: airport)
        }
        // A two-day conference every third month.
        if month % 3 == 1 && weekday == 4 && (22...28).contains(dom) {
            allDay("fx-conf-\(day)", "fx-work", "Vietnam Web Summit", firstDay: day, days: 2,
                   location: "White Palace, Hoang Van Thu")
        }
        if month == 3 && dom == 14 {
            allDay("fx-bday-\(day)", "fx-family", "Mom's birthday", firstDay: day, days: 1)
        }
    }

    private mutating func holidays(_ year: Int, within days: ClosedRange<Int>) {
        let cal = indexer.calendar
        func day(_ m: Int, _ d: Int) -> Int? {
            cal.date(from: DateComponents(year: year, month: m, day: d)).map { indexer.index(of: $0) }
        }
        // Lunar dates for the years the fixtures can reach.
        let tet: [Int: (Int, Int)] = [2024: (2, 10), 2025: (1, 29), 2026: (2, 17), 2027: (2, 6), 2028: (1, 26), 2029: (2, 13)]
        let hungKings: [Int: (Int, Int)] = [2024: (4, 18), 2025: (4, 7), 2026: (4, 26), 2027: (4, 16), 2028: (4, 4), 2029: (4, 23)]
        var list: [(title: String, month: Int, day: Int, length: Int)] = [
            ("New Year's Day", 1, 1, 1), ("Valentine's Day", 2, 14, 1), ("International Women's Day", 3, 8, 1),
            ("Reunification Day", 4, 30, 1), ("Labour Day", 5, 1, 1), ("National Day", 9, 2, 2),
            ("Vietnamese Women's Day", 10, 20, 1), ("Teachers' Day", 11, 20, 1), ("Christmas Eve", 12, 24, 1),
            ("Christmas Day", 12, 25, 1),
        ]
        if let t = tet[year] { list.append(("Tết holiday", t.0, t.1 - 1, 5)) }
        if let h = hungKings[year] { list.append(("Hung Kings' Commemoration", h.0, h.1, 1)) }
        for (i, h) in list.enumerated() {
            guard let first = day(h.month, h.day), days.contains(first) else { continue }
            allDay("fx-hol-\(year)-\(i)", "fx-holidays", h.title, firstDay: first, days: h.length)
        }
    }
}
