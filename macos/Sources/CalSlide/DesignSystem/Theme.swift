// DesignSystem/Theme.swift — CalSlide's design tokens (DESIGN.md §3). Views and the canvas take every
// colour, spacing, radius, size and duration from here; a new value means a new token.
import AppKit
import SwiftUI

enum Theme {
    // MARK: Colours (resolve per appearance)

    static let accent = dynamic(light: 0x0F7C74, dark: 0x3CC4B4)
    static let onAccent = dynamic(light: 0xFFFFFF, dark: 0x06201D)
    static let accentSoft = dynamic(light: 0xDCEFEC, dark: 0x173A36)
    /// The now line and the overlap dot.
    static let now = dynamic(light: 0xE5484D, dark: 0xFF6B6F)
    /// Saturday/Sunday column wash.
    static let weekend = NSColor(name: "calslide.weekend") { appearance in
        isDark(appearance) ? NSColor(white: 1, alpha: 0.03) : NSColor(white: 0, alpha: 0.025)
    }

    /// The canvas behind the day columns.
    static let canvas = NSColor.textBackgroundColor
    /// The open day's agenda card (with a separator stroke).
    static let card = NSColor.controlBackgroundColor

    /// An event's fill: its calendar colour as a tint, stronger in dark mode so it stays visible.
    static func eventFill(_ color: NSColor) -> NSColor {
        NSColor(name: nil) { appearance in
            color.withAlphaComponent(eventFillAlpha(dark: isDark(appearance)))
        }
    }

    /// Alpha of `eventFill` (the canvas resolves calendar colours itself, per frame).
    static func eventFillAlpha(dark: Bool) -> CGFloat { dark ? 0.34 : 0.18 }
    /// Alpha of a narrow event drawn as a tick in time-slot mode (stacked ticks are solid).
    static func eventTickAlpha(dark: Bool) -> CGFloat { dark ? 0.75 : 0.6 }
    /// Alpha of the backdrop behind hour labels, so they stay readable over events.
    static let hourLabelBackdropAlpha: CGFloat = 0.85

    /// Year overview band: bar opacity runs from `barMinAlpha` (any event) to `barMaxAlpha` at `busyFull` hours.
    enum Overview {
        static let busyFull: Double = 8
        static let barMinAlpha: CGFloat = 0.35
        static let barMaxAlpha: CGFloat = 0.75
        /// Side inset of the year inside the band.
        static let inset: CGFloat = 8
        /// Top of the bar area (month labels sit above it).
        static let barsTop: CGFloat = 14
        static let barsBottomInset: CGFloat = 6
        static let barGap: CGFloat = 0.5
        static let minBarWidth: CGFloat = 0.6
        static let allDayMark: CGFloat = 2
        static let nowTick: CGFloat = 1.5
    }

    // MARK: Spacing, radius, size

    enum Space {
        static let xxs: CGFloat = 2
        static let xs: CGFloat = 4
        static let s: CGFloat = 8
        static let m: CGFloat = 12
        static let l: CGFloat = 16
        static let xl: CGFloat = 24
    }

    enum Radius {
        static let event: CGFloat = 5
        static let allDay: CGFloat = 4
        static let card: CGFloat = 10
        static let todayBadge: CGFloat = 7
        static let spanOutline: CGFloat = 4
        static let compactBadge: CGFloat = 5
        static let swatch: CGFloat = 2.5
        static let slotTick: CGFloat = 2
        static let hourLabel: CGFloat = 3
    }

    /// Positions inside the 50 pt day header (baselines and tops, from the header's top edge).
    enum Header {
        static let weekdayBaseline: CGFloat = 16
        static let dateBaseline: CGFloat = 38
        static let badgeTop: CGFloat = 20
        static let compactDateBaseline: CGFloat = 37
        static let compactBadgeTop: CGFloat = 25
        static let compactBadgeHeight: CGFloat = 16
        static let compactMonthBaseline: CGFloat = 46
        static let sparseBaseline: CGFloat = 18
        static let sparseWeekBaseline: CGFloat = 42
        static let todayBarTop: CGFloat = 26
    }

    enum Size {
        static let overview: CGFloat = 46
        static let header: CGFloat = 50
        static let allDayRow: CGFloat = 17
        static let allDayMaxRows = 3
        static let stackedRow: CGFloat = 20
        static let stackedRowTitle: CGFloat = 18
        static let stackedTick: CGFloat = 5
        static let agendaRow: CGFloat = 34
        static let openDay: CGFloat = 250
        static let eventStripe: CGFloat = 3
        static let overlapDot: CGFloat = 3
        static let spanOutlineWidth: CGFloat = 1.5
        /// Today's date badge: at least this wide, this tall.
        static let todayBadge = CGSize(width: 24, height: 24)
        /// Today marker under a narrow header.
        static let todayBar: CGFloat = 4
        static let allDayBar: CGFloat = 15
        static let nowLine: CGFloat = 2
        static let nowDot: CGFloat = 4
        static let gridLine: CGFloat = 1
        /// Padding above/below the event area.
        static let contentInset: CGFloat = 6
        /// Inset of event rows inside their column.
        static let eventInset: CGFloat = 3
        /// The open-day card's inset from its column (x) and from the canvas edges (y).
        static let cardInset = CGSize(width: 2, height: 4)
        /// Column width for the full header (weekday + large date).
        static let headerFullMin: CGFloat = 24
        /// Column width for the compact header (letter + small date); below it, sparse labels only.
        static let headerCompactMin: CGFloat = 15
        /// Minimum gap between sparse header labels.
        static let sparseLabelGap: CGFloat = 34
        /// Width of the Click-mode hover card and the details popover.
        static let hoverCard: CGFloat = 260
        static let detailPopover: CGFloat = 320
        /// Events listed in a hover card before "N more".
        static let hoverCardMaxEvents = 9
        static let calendarSwatch: CGFloat = 8
        static let windowDefault = CGSize(width: 1180, height: 720)
        static let windowMinimum = CGSize(width: 720, height: 480)
    }

    enum Motion {
        /// Time for the slide (focus + open progress) to settle.
        static let slideResponse: Double = 0.2
        /// Delay before the Click-mode hover card appears.
        static let hoverDelay: Double = 0.12
        /// Gaussian falloff of the slide, in days.
        static let slideSigma: Double = 0.9
        /// ω·t at which a critically damped spring is 98 % settled: ω = settleRatio / slideResponse.
        static let settleRatio: Double = 5.83
    }

    // MARK: Helpers

    private static func dynamic(light: UInt32, dark: UInt32) -> NSColor {
        NSColor(name: nil) { appearance in isDark(appearance) ? rgb(dark) : rgb(light) }
    }

    private static func rgb(_ hex: UInt32) -> NSColor {
        NSColor(srgbRed: CGFloat((hex >> 16) & 0xFF) / 255, green: CGFloat((hex >> 8) & 0xFF) / 255,
                blue: CGFloat(hex & 0xFF) / 255, alpha: 1)
    }

    static func isDark(_ appearance: NSAppearance) -> Bool {
        appearance.bestMatch(from: [.aqua, .darkAqua, .accessibilityHighContrastAqua,
                                    .accessibilityHighContrastDarkAqua])
            .map { $0 == .darkAqua || $0 == .accessibilityHighContrastDarkAqua } ?? false
    }
}

extension Color {
    static let calSlideAccent = Color(nsColor: Theme.accent)
}
