// Data/CombinedSource.swift — the calendars of a base source (EventKit, or fixtures) plus, while the
// "Show ZenTask tasks" setting is on, the ZenTask lists from the local feed. Access comes from the base
// source alone. Read-only like both of them.
import CalSlideCore
import Foundation
import Observation

@MainActor
final class CombinedSource: EventSource {
    private let base: EventSource
    let zentask: ZenTaskSource
    private weak var prefs: Prefs?
    var onChange: (@MainActor () -> Void)?
    /// The ZenTask part changed (the feed, or the setting): the store can swap just those events instead of
    /// refetching every month from EventKit. Without a handler, `onChange` is called as for any change.
    var onTasksChange: (@MainActor () -> Void)?

    init(base: EventSource, zentask: ZenTaskSource) {
        self.base = base
        self.zentask = zentask
        base.onChange = { [weak self] in self?.onChange?() }
        zentask.onChange = { [weak self] in self?.tasksChanged() }
    }

    /// Takes the setting from `prefs` and reports a change whenever it flips.
    func bind(prefs: Prefs) {
        self.prefs = prefs
        followToggle()
    }

    private func followToggle() {
        withObservationTracking {
            _ = prefs?.zentask
        } onChange: { [weak self] in
            Task { @MainActor [weak self] in
                self?.tasksChanged()
                self?.followToggle()
            }
        }
    }

    private func tasksChanged() {
        if let onTasksChange { onTasksChange() } else { onChange?() }
    }

    /// The ZenTask events overlapping `range` (none while the setting is off).
    func taskEvents(in range: Range<Date>) -> [CalEvent] { feed?.events(in: range) ?? [] }

    /// ZenTask's part: nothing while the setting is off.
    private var feed: ZenTaskFeed? { prefs?.zentask == false ? nil : zentask.feed }

    var access: CalendarAccess { base.access }
    func requestAccess() async -> CalendarAccess { await base.requestAccess() }

    func calendars() -> [CalendarInfo] { base.calendars() + (feed?.calendars() ?? []) }

    func events(in range: Range<Date>) async -> [CalEvent] {
        // The base fetch can take a while (EventKit's first one at launch): read the tasks only after it, so
        // they are current when the caller stores the month.
        let events = await base.events(in: range)
        return events + (feed?.events(in: range) ?? [])
    }
}
