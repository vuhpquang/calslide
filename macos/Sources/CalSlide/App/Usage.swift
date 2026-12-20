// App/Usage.swift — anonymous usage analytics (app-shell's TelemetryKit → pulse.vuhpquang.com).
// `feature_opened {feature}` with a fixed id per entry point; never calendar names, event titles, dates or
// any other calendar content. Each id is sent at most once per 10 minutes, so sliding and paging all day
// still costs one event per window. Off in Settings → Updates → "Share anonymous usage data".
import Foundation
import TelemetryKit

/// The `feature` ids CalSlide reports. A file format for the dashboards: add cases, never rename one.
enum UsageFeature: String, CaseIterable {
    /// A day slid open (Slide: the pointer over a day; Click: a click on it).
    case dayOpened = "day_opened"
    /// ← / → (a page of days in the Timeline, a month in Tiles).
    case pageNavigation = "page_navigation"
    /// Pinch, + / −, or the zoom buttons (Timeline only).
    case zoom
    /// Today (T, the toolbar button, View → Today).
    case today
    /// A click or drag on the year band.
    case yearBand = "year_band"
    case viewTimeline = "view_timeline"
    case viewTiles = "view_tiles"
    /// Slide ↔ Click.
    case interactionMode = "interaction_mode"
    /// A calendar or account shown or hidden in the sidebar.
    case calendarFilter = "calendar_filter"
    /// An event's details popover.
    case eventDetails = "event_details"
    case daySummary = "day_summary"
    /// The highlight editor (a new highlight or an edit).
    case highlightEditor = "highlight_editor"
    case settings
    case about
}

/// Same id at most once per `interval`. Pure, so tests drive the clock.
struct FeatureThrottle {
    static let interval: TimeInterval = 10 * 60

    private var lastSent: [UsageFeature: Date] = [:]

    mutating func allows(_ feature: UsageFeature, at now: Date) -> Bool {
        if let last = lastSent[feature], now.timeIntervalSince(last) < Self.interval { return false }
        lastSent[feature] = now
        return true
    }
}

@MainActor
enum Usage {
    private static var throttle = FeatureThrottle()

    /// Records `feature_opened` for `feature` (throttled). A no-op until `Shell.startTelemetry()` ran
    /// (snapshots, the bench and tests never configure it) and while the user turned sharing off.
    static func opened(_ feature: UsageFeature) {
        guard let telemetry = Telemetry.shared, telemetry.isEnabled,
              throttle.allows(feature, at: Date()) else { return }
        telemetry.track("feature_opened", ["feature": .string(feature.rawValue)])
    }
}
