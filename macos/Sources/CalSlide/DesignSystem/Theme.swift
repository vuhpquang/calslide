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

    /// An event's fill: its calendar colour as a tint, stronger in dark mode so it stays visible.
    static func eventFill(_ color: NSColor) -> NSColor {
        NSColor(name: nil) { appearance in
            color.withAlphaComponent(isDark(appearance) ? 0.34 : 0.18)
        }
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
