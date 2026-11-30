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

    init(base: EventSource, zentask: ZenTaskSource) {
        self.base = base
        self.zentask = zentask
        base.onChange = { [weak self] in self?.onChange?() }
        zentask.onChange = { [weak self] in self?.onChange?() }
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
                self?.onChange?()
                self?.followToggle()
            }
        }
    }

    /// ZenTask's part: nothing while the setting is off.
    private var feed: ZenTaskFeed? { prefs?.zentask == false ? nil : zentask.feed }

    var access: CalendarAccess { base.access }
    func requestAccess() async -> CalendarAccess { await base.requestAccess() }

    func calendars() -> [CalendarInfo] { base.calendars() + (feed?.calendars() ?? []) }

    func events(in range: Range<Date>) async -> [CalEvent] {
        let extra = feed?.events(in: range) ?? []
        return await base.events(in: range) + extra
    }
}
