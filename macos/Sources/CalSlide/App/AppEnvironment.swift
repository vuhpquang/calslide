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
        env.followSystemCalendar()
        env.zenTask?.start()
        env.spanAutosave = SpanAutosave(model: env.timeline) { [weak prefs = env.prefs] in prefs?.span = $0 }
        return env
    }()

    let indexer: DayIndexer
    let prefs: Prefs
    let store: CalendarStore
    let timeline: TimelineModel
    /// Saves the visible span once it settles (the app's environment only; snapshots and tests don't save).
    var spanAutosave: SpanAutosave?
    /// The ZenTask feed reader, when the source includes one (the app's own; tests and snapshots may not).
    let zenTask: ZenTaskSource?

    init(source: EventSource, defaults: UserDefaults, calendar: Calendar = .current,
         reduceMotion: Bool = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion,
         clock: @escaping () -> Date = { Date() }) {
        indexer = DayIndexer(calendar: calendar)
        prefs = Prefs(defaults: defaults, reduceMotion: reduceMotion)
        let combined = source as? CombinedSource
        zenTask = combined?.zentask
        combined?.bind(prefs: prefs)
        store = CalendarStore(source: source, indexer: indexer, prefs: prefs)
        timeline = TimelineModel(indexer: indexer, prefs: prefs, store: store, reduceMotion: reduceMotion, clock: clock)
    }

    /// Forces the chosen appearance on every window (main, Settings, About, popovers) and keeps doing so when
    /// the choice changes; `system` clears it. Canvases re-resolve on `viewDidChangeEffectiveAppearance`.
    func followAppearance() {
        NSApp.appearance = withObservationTracking({ prefs.appearance.nsAppearance }, onChange: { [weak self] in
            Task { @MainActor in self?.followAppearance() }
        })
    }

    /// A new time zone or locale applies without a restart: the one `DayIndexer` switches calendar (everything
    /// holding it follows), the store refetches, the timeline keeps the date it showed.
    private func followSystemCalendar() {
        for name in [Notification.Name.NSSystemTimeZoneDidChange, NSLocale.currentLocaleDidChangeNotification] {
            NotificationCenter.default.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated {
                    NSTimeZone.resetSystemTimeZone()
                    self?.useCalendar(.current)
                }
            }
        }
    }

    /// Switches to `calendar` (the system's new time zone or locale), keeping the visible date.
    func useCalendar(_ calendar: Calendar) {
        // A notification that changes nothing (an automatic zone re-check after wake) must not empty the views.
        guard calendar != indexer.calendar else { return }
        let dates = timeline.visibleDates()
        indexer.update(calendar: calendar)
        store.calendarChanged()
        timeline.calendarChanged(keeping: dates)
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
