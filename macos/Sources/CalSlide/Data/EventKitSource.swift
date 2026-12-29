// Data/EventKitSource.swift — the user's calendars through EventKit (iCloud, Google, Exchange, CalDAV,
// subscriptions: whatever macOS syncs). Read-only: this file only asks for access, lists and reads.
import AppKit
import CalSlideCore
import CoreGraphics
import EventKit
import Foundation

@MainActor
final class EventKitSource: NSObject, EventSource {
    /// EKEventStore isn't Sendable; it is created here and only handed to a detached reader as `Unchecked`.
    /// Apple documents `events(matching:)` as safe (and recommended) to call off the main thread.
    /// Replaced once when access is granted outside the app: a store made before the grant may see no calendars.
    private var ekStore = EKEventStore()
    private var changeDebounce: Task<Void, Never>?
    private var accessSeen: AccessWatcher

    var onChange: (@MainActor () -> Void)?

    override init() {
        accessSeen = AccessWatcher(Self.currentAccess)
        super.init()
        // Selector-based observers are removed automatically when the object goes away.
        observe(ekStore)
        // Access can be turned on (or off) in System Settings while CalSlide runs; the denied screen says
        // "…then come back here", so recheck whenever the app becomes active.
        NotificationCenter.default.addObserver(self, selector: #selector(appBecameActive(_:)),
                                               name: NSApplication.didBecomeActiveNotification, object: nil)
    }

    private func observe(_ eventStore: EKEventStore) {
        NotificationCenter.default.addObserver(self, selector: #selector(eventStoreChanged(_:)),
                                               name: .EKEventStoreChanged, object: eventStore)
    }

    var access: CalendarAccess { Self.currentAccess }

    private static var currentAccess: CalendarAccess {
        switch EKEventStore.authorizationStatus(for: .event) {
        case .fullAccess: .granted
        case .notDetermined: .notDetermined
        default: .denied
        }
    }

    func requestAccess() async -> CalendarAccess {
        guard access == .notDetermined else { return access }
        let reader = Unchecked(ekStore)
        _ = await withCheckedContinuation { (done: CheckedContinuation<Bool, Never>) in
            reader.value.requestFullAccessToEvents { granted, _ in done.resume(returning: granted) }
        }
        // The store reloads after this returns; don't report the same change again on the next activation.
        _ = accessSeen.update(access)
        return access
    }

    func calendars() -> [CalendarInfo] {
        guard access == .granted else { return [] }
        return ekStore.calendars(for: .event).map { cal in
            CalendarInfo(id: cal.calendarIdentifier, title: cal.title, color: Self.rgba(cal.cgColor),
                         sourceID: cal.source?.sourceIdentifier ?? "", sourceTitle: cal.source?.title ?? "")
        }
        .sorted { ($0.sourceTitle, $0.title) < ($1.sourceTitle, $1.title) }
    }

    func events(in range: Range<Date>) async -> [CalEvent] {
        guard access == .granted else { return [] }
        let predicate = Unchecked(ekStore.predicateForEvents(withStart: range.lowerBound, end: range.upperBound,
                                                             calendars: nil))
        let reader = Unchecked(ekStore)
        return await Task.detached(priority: .userInitiated) {
            reader.value.events(matching: predicate.value).map(Self.convert)
        }.value
    }

    /// EventKit posts on any thread and often in bursts while syncing: coalesce, then hop to the main actor.
    @objc nonisolated private func eventStoreChanged(_ note: Notification) {
        Task { @MainActor [weak self] in self?.scheduleChange() }
    }

    @objc nonisolated private func appBecameActive(_ note: Notification) {
        Task { @MainActor [weak self] in self?.recheckAccess() }
    }

    /// Fires `onChange` only when access really changed since it was last seen.
    private func recheckAccess() {
        let wasGranted = accessSeen.last == .granted
        guard accessSeen.update(access) else { return }
        if access == .granted && !wasGranted {
            NotificationCenter.default.removeObserver(self, name: .EKEventStoreChanged, object: ekStore)
            ekStore = EKEventStore()
            observe(ekStore)
        }
        changeDebounce?.cancel()
        onChange?()
    }

    private func scheduleChange() {
        changeDebounce?.cancel()
        changeDebounce = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(250))
            guard !Task.isCancelled else { return }
            self?.onChange?()
        }
    }

    // MARK: Conversion (off the main actor)

    nonisolated static func convert(_ event: EKEvent) -> CalEvent {
        let start: Date = event.startDate
        let base: String = event.eventIdentifier ?? event.calendarItemIdentifier
        let attendees = (event.attendees ?? []).map { person -> String in
            let raw = person.name ?? person.url.absoluteString
            return raw.hasPrefix("mailto:") ? String(raw.dropFirst("mailto:".count)) : raw
        }
        return CalEvent(
            id: "\(base)@\(Int(start.timeIntervalSince1970))",
            calendarID: event.calendar?.calendarIdentifier ?? "",
            title: event.title ?? "",
            start: start,
            end: event.endDate ?? start,
            isAllDay: event.isAllDay,
            location: event.location,
            notes: event.notes,
            url: event.url ?? MeetingLink.find(in: event.notes) ?? MeetingLink.find(in: event.location),
            attendees: attendees,
            calendarURL: CalendarAppLink.url(itemID: event.calendarItemIdentifier,
                                             occurrence: event.hasRecurrenceRules ? event.occurrenceDate : nil,
                                             timeZone: event.isAllDay ? nil : event.timeZone)
        )
    }

    nonisolated static func rgba(_ color: CGColor?) -> RGBA {
        guard let color, let srgb = CGColorSpace(name: CGColorSpace.sRGB),
              let c = color.converted(to: srgb, intent: .defaultIntent, options: nil)?.components,
              c.count >= 3 else {
            return RGBA(r: 0.5, g: 0.5, b: 0.5)
        }
        return RGBA(r: Double(c[0]), g: Double(c[1]), b: Double(c[2]), a: c.count > 3 ? Double(c[3]) : 1)
    }
}

/// Carries a non-Sendable EventKit object into the detached reader. Only for reads EventKit allows off-main.
private struct Unchecked<T>: @unchecked Sendable {
    let value: T
    init(_ value: T) { self.value = value }
}
