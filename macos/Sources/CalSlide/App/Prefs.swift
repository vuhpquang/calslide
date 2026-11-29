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
    }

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
    }

    /// The saved window, or the month containing `today`.
    func initialSpan(indexer: DayIndexer, today: Date = Date()) -> TimeSpan {
        span ?? TimeSpan.month(containing: indexer.index(of: today), indexer: indexer)
    }
}
