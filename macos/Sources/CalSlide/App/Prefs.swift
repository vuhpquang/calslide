// App/Prefs.swift — the viewer's choices, each saved the moment it changes.
// Keys and raw values are a file format: never rename them, add new ones.
import AppKit
import CalSlideCore
import Foundation
import Observation

enum ViewMode: String, Codable, Sendable {
    case timeline
    case tiles
}

/// How times are written (event times, hour labels, popovers). `system` follows the locale and the user's
/// 24-hour setting.
enum TimeFormat: String, CaseIterable, Sendable {
    case system
    case h12
    case h24

    /// A formatter for "9:30" / "9:30 AM" / "09:30" in `calendar`'s locale and time zone.
    func formatter(calendar: Calendar) -> DateFormatter {
        let f = DateFormatter()
        f.calendar = calendar
        f.timeZone = calendar.timeZone
        f.locale = calendar.locale ?? .autoupdatingCurrent
        switch self {
        case .system: f.setLocalizedDateFormatFromTemplate("jmm")
        case .h12: f.setLocalizedDateFormatFromTemplate("hmma")
        case .h24: f.setLocalizedDateFormatFromTemplate("HHmm")
        }
        return f
    }
}

/// Light, Dark, or whatever macOS uses. Raw values are stored (`calslide.appearance`).
enum AppearanceMode: String, CaseIterable, Sendable {
    case system
    case light
    case dark

    /// The appearance to force on the app, nil to follow the system.
    var nsAppearance: NSAppearance? {
        switch self {
        case .system: nil
        case .light: NSAppearance(named: .aqua)
        case .dark: NSAppearance(named: .darkAqua)
        }
    }
}

/// What the window shows when CalSlide opens.
enum LaunchShows: String, CaseIterable, Sendable {
    /// The month containing today.
    case thisMonth
    /// The span that was visible at quit (the month containing today until there is one).
    case lastPlace
}

@MainActor
@Observable
final class Prefs {
    enum Key {
        static let view = "calslide.view"
        static let interaction = "calslide.interaction"
        static let interactionChosen = "calslide.interactionChosen"
        static let timeSlots = "calslide.timeSlots"
        static let span = "calslide.span"
        static let hiddenCalendars = "calslide.hiddenCalendars"
        static let hourStart = "calslide.hourStart"
        static let hourEnd = "calslide.hourEnd"
        static let weekNumbers = "calslide.weekNumbers"
        static let sidebarVisible = "calslide.sidebarVisible"
        static let todayBorder = "calslide.today.border"
        static let todayBackground = "calslide.today.background"
        static let todayBadge = "calslide.today.badge"
        static let accent = "calslide.accent"
        static let firstWeekday = "calslide.firstWeekday"
        static let timeFormat = "calslide.timeFormat"
        static let shadeWeekends = "calslide.shadeWeekends"
        static let appearance = "calslide.appearance"
        static let workDays = "calslide.workDays"
        static let workStart = "calslide.workStart"
        static let workEnd = "calslide.workEnd"
        static let shadeOffHours = "calslide.shadeOffHours"
        static let zentask = "calslide.zentask"
        static let showOverview = "calslide.showOverview"
        static let launchShows = "calslide.launchShows"
        /// JSON array of `Highlight` (a file format: fields are added, never renamed).
        static let highlights = "calslide.highlights"
        /// The selected Settings pane (stored by `@AppStorage` in `CalSlideApp`).
        static let settingsPane = "calslide.settings.pane"
    }

    /// The first-day-of-week choices: 0 = the system's, 1 = Sunday, 2 = Monday, 7 = Saturday.
    static let firstWeekdayChoices = [0, 2, 1, 7]

    @ObservationIgnored private let defaults: UserDefaults

    var view: ViewMode { didSet { defaults.set(view.rawValue, forKey: Key.view) } }

    /// Slide or Click. Until the user picks one, Reduce Motion picks Click. Setting it counts as picking.
    var interaction: Interaction {
        didSet {
            defaults.set(interaction.rawValue, forKey: Key.interaction)
            if !interactionChosen { interactionChosen = true }
        }
    }

    var interactionChosen: Bool { didSet { defaults.set(interactionChosen, forKey: Key.interactionChosen) } }

    /// On: events sit at their hour. Off (default, direction C): each day's events are stacked.
    var timeSlots: Bool { didSet { defaults.set(timeSlots, forKey: Key.timeSlots) } }

    /// The last visible window; nil until the user has moved (then the month containing today is shown).
    var span: TimeSpan? {
        didSet {
            if let span, let data = try? JSONEncoder().encode(span) {
                defaults.set(data, forKey: Key.span)
            } else {
                defaults.set(nil, forKey: Key.span)
            }
        }
    }

    /// Hidden calendar ids. A calendar not listed here is shown, so new calendars appear by themselves.
    var hiddenCalendars: Set<String> {
        didSet { defaults.set(hiddenCalendars.sorted(), forKey: Key.hiddenCalendars) }
    }

    var hourStart: Int { didSet { defaults.set(hourStart, forKey: Key.hourStart) } }
    var hourEnd: Int { didSet { defaults.set(hourEnd, forKey: Key.hourEnd) } }
    /// Both hours at once, always valid (Settings sets it through `withStart` / `withEnd`).
    var hourRange: HourRange {
        get { HourRange(start: hourStart, end: hourEnd) }
        set {
            let valid = HourRange.sanitized(start: newValue.start, end: newValue.end)
            if hourStart != valid.start { hourStart = valid.start }
            if hourEnd != valid.end { hourEnd = valid.end }
        }
    }

    var weekNumbers: Bool { didSet { defaults.set(weekNumbers, forKey: Key.weekNumbers) } }
    var sidebarVisible: Bool { didSet { defaults.set(sidebarVisible, forKey: Key.sidebarVisible) } }

    /// Today's highlight (Settings → Appearance): each part switchable, all three on by default.
    var todayBorder: Bool { didSet { defaults.set(todayBorder, forKey: Key.todayBorder) } }
    var todayBackground: Bool { didSet { defaults.set(todayBackground, forKey: Key.todayBackground) } }
    var todayBadge: Bool { didSet { defaults.set(todayBadge, forKey: Key.todayBadge) } }

    /// The accent as stored (`AccentChoice.rawValue`). Setting it makes it the accent `Theme` resolves.
    var accent: String {
        didSet {
            defaults.set(accent, forKey: Key.accent)
            Theme.setAccent(AccentChoice.parse(accent))
        }
    }

    var accentChoice: AccentChoice {
        get { AccentChoice.parse(accent) }
        set { accent = newValue.rawValue }
    }

    /// 0 = the system's first day of the week, else 1 = Sunday … 7 = Saturday (one of `firstWeekdayChoices`).
    var firstWeekday: Int { didSet { defaults.set(firstWeekday, forKey: Key.firstWeekday) } }
    var timeFormat: TimeFormat { didSet { defaults.set(timeFormat.rawValue, forKey: Key.timeFormat) } }
    /// The wash over days off (the weekdays that aren't work days; Saturday and Sunday by default). The key
    /// keeps its old name.
    var shadeWeekends: Bool { didSet { defaults.set(shadeWeekends, forKey: Key.shadeWeekends) } }
    /// System / Light / Dark. Applied to the whole app by `AppEnvironment.followAppearance()`.
    var appearance: AppearanceMode { didSet { defaults.set(appearance.rawValue, forKey: Key.appearance) } }
    /// Calendar weekdays (1 = Sunday … 7 = Saturday) that are work days; may be empty.
    var workDays: Set<Int> { didSet { defaults.set(workDays.sorted(), forKey: Key.workDays) } }
    /// Working hours, minutes since midnight in 30-minute steps (always valid, see `workingTime`).
    var workStart: Int { didSet { defaults.set(workStart, forKey: Key.workStart) } }
    var workEnd: Int { didSet { defaults.set(workEnd, forKey: Key.workEnd) } }
    /// With time slots on, the hours outside working time get the days-off wash.
    var shadeOffHours: Bool { didSet { defaults.set(shadeOffHours, forKey: Key.shadeOffHours) } }
    /// Show the dated ZenTask tasks from the local feed (Settings → Calendars; the section only exists while
    /// the feed file does).
    var zentask: Bool { didSet { defaults.set(zentask, forKey: Key.zentask) } }
    /// All of it at once, always valid (Settings sets it).
    var workingTime: WorkingTime {
        get { WorkingTime(days: workDays, start: workStart, end: workEnd) }
        set {
            let valid = WorkingTime.sanitized(days: newValue.days, start: newValue.start, end: newValue.end)
            if workDays != valid.days { workDays = valid.days }
            if workStart != valid.start { workStart = valid.start }
            if workEnd != valid.end { workEnd = valid.end }
        }
    }
    /// The year overview band above the canvas.
    var showOverview: Bool { didSet { defaults.set(showOverview, forKey: Key.showOverview) } }
    var launchShows: LaunchShows { didSet { defaults.set(launchShows.rawValue, forKey: Key.launchShows) } }

    /// The user's highlighted days, in creation order (the last one covering a day gives its tint). CalSlide's
    /// own data: never written to a calendar.
    private(set) var highlights: [Highlight] {
        didSet {
            defaults.set(Highlights.encode(highlights), forKey: Key.highlights)
            highlightsRevision &+= 1
        }
    }

    /// Bumps with every change of `highlights`: caches compare this instead of the whole list.
    @ObservationIgnored private(set) var highlightsRevision = 0

    /// Adds `highlight` (sanitized) at the end.
    func addHighlight(_ highlight: Highlight) {
        highlights.append(highlight.sanitized())
    }

    /// Replaces the highlight with the same id (sanitized); unknown ids are ignored.
    func updateHighlight(_ highlight: Highlight) {
        guard let i = highlights.firstIndex(where: { $0.id == highlight.id }) else { return }
        highlights[i] = highlight.sanitized()
    }

    func removeHighlight(id: UUID) {
        highlights.removeAll { $0.id == id }
    }

    init(defaults: UserDefaults,
         reduceMotion: Bool = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion) {
        self.defaults = defaults
        view = defaults.string(forKey: Key.view).flatMap(ViewMode.init(rawValue:)) ?? .timeline
        let chosen = defaults.bool(forKey: Key.interactionChosen)
        interactionChosen = chosen
        let stored = defaults.string(forKey: Key.interaction).flatMap(Interaction.init(rawValue:))
        interaction = (chosen ? stored : nil) ?? (reduceMotion ? .click : .slide)
        timeSlots = defaults.object(forKey: Key.timeSlots) as? Bool ?? false
        span = defaults.data(forKey: Key.span).flatMap { try? JSONDecoder().decode(TimeSpan.self, from: $0) }
        hiddenCalendars = Set(defaults.stringArray(forKey: Key.hiddenCalendars) ?? [])
        let hours = HourRange.sanitized(start: defaults.object(forKey: Key.hourStart) as? Int ?? HourRange.all.start,
                                        end: defaults.object(forKey: Key.hourEnd) as? Int ?? HourRange.all.end)
        hourStart = hours.start
        hourEnd = hours.end
        weekNumbers = defaults.object(forKey: Key.weekNumbers) as? Bool ?? false
        sidebarVisible = defaults.object(forKey: Key.sidebarVisible) as? Bool ?? false
        todayBorder = defaults.object(forKey: Key.todayBorder) as? Bool ?? true
        todayBackground = defaults.object(forKey: Key.todayBackground) as? Bool ?? true
        todayBadge = defaults.object(forKey: Key.todayBadge) as? Bool ?? true
        let accent = defaults.string(forKey: Key.accent) ?? AccentChoice.teal.rawValue
        self.accent = accent
        let weekday = defaults.object(forKey: Key.firstWeekday) as? Int ?? 0
        firstWeekday = Self.firstWeekdayChoices.contains(weekday) ? weekday : 0
        timeFormat = defaults.string(forKey: Key.timeFormat).flatMap(TimeFormat.init(rawValue:)) ?? .system
        shadeWeekends = defaults.object(forKey: Key.shadeWeekends) as? Bool ?? true
        appearance = defaults.string(forKey: Key.appearance).flatMap(AppearanceMode.init(rawValue:)) ?? .system
        let work = WorkingTime.sanitized(
            days: Set((defaults.array(forKey: Key.workDays) as? [Int]) ?? Array(WorkingTime.standard.days)),
            start: defaults.object(forKey: Key.workStart) as? Int ?? WorkingTime.standard.start,
            end: defaults.object(forKey: Key.workEnd) as? Int ?? WorkingTime.standard.end)
        workDays = work.days
        workStart = work.start
        workEnd = work.end
        shadeOffHours = defaults.object(forKey: Key.shadeOffHours) as? Bool ?? true
        zentask = defaults.object(forKey: Key.zentask) as? Bool ?? true
        showOverview = defaults.object(forKey: Key.showOverview) as? Bool ?? true
        launchShows = defaults.string(forKey: Key.launchShows).flatMap(LaunchShows.init(rawValue:)) ?? .lastPlace
        highlights = defaults.data(forKey: Key.highlights).map(Highlights.decode) ?? []
        Theme.setAccent(AccentChoice.parse(accent))
    }

    /// The first day of the week in effect: the chosen one, or `system` (the calendar's) when none is.
    func effectiveFirstWeekday(system: Int) -> Int {
        firstWeekday == 0 ? system : firstWeekday
    }

    /// Where I left off (the saved window, when there is one), or the month containing `today`.
    func initialSpan(indexer: DayIndexer, today: Date = Date()) -> TimeSpan {
        let month = TimeSpan.month(containing: indexer.index(of: today), indexer: indexer)
        return launchShows == .lastPlace ? span ?? month : month
    }
}
