// App/AppEnvironment.swift — the app's one set of models: the day indexer (one instance; it caches), the
// prefs, the calendar store and the timeline. Snapshot and bench runs build their own with fixtures.
import AppKit
import CalSlideCore
import Foundation

@MainActor
final class AppEnvironment {
    static let shared: AppEnvironment = {
        let env = AppEnvironment(source: DataSourceChoice.make(now: Date()), defaults: CalSlideDefaults.store)
        env.followReduceMotion()
        return env
    }()

    let indexer: DayIndexer
    let prefs: Prefs
    let store: CalendarStore
    let timeline: TimelineModel

    init(source: EventSource, defaults: UserDefaults, calendar: Calendar = .current,
         reduceMotion: Bool = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion,
         clock: @escaping () -> Date = { Date() }) {
        indexer = DayIndexer(calendar: calendar)
        prefs = Prefs(defaults: defaults, reduceMotion: reduceMotion)
        store = CalendarStore(source: source, indexer: indexer, prefs: prefs)
        timeline = TimelineModel(indexer: indexer, prefs: prefs, store: store, reduceMotion: reduceMotion, clock: clock)
    }

    /// Reduce Motion can change while the app runs; the slide follows it.
    private func followReduceMotion() {
        NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.accessibilityDisplayOptionsDidChangeNotification, object: nil, queue: .main
        ) { [weak timeline] _ in
            MainActor.assumeIsolated {
                timeline?.reduceMotion = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
            }
        }
    }
}
