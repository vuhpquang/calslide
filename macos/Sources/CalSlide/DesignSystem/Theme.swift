// DesignSystem/Theme.swift — CalSlide's design tokens (DESIGN.md §3). Views and the canvas take every
// colour, spacing, radius, size and duration from here; a new value means a new token.
import AppKit
import CalSlideCore
import SwiftUI

enum Theme {
    // MARK: Colours (resolve per appearance)

    /// The owner's accent (`AccentChoice`, teal by default: `#0F7C74` / `#3CC4B4`). These resolve the current
    /// choice whenever they are resolved, so a canvas that caches its palette re-resolves when the choice
    /// changes (its cache is keyed on appearance and accent).
    static let accent = NSColor(name: "calslide.accent") { appearance in
        let c = AccentState.shared.resolved
        return isDark(appearance) ? c.accent.dark : c.accent.light
    }
    static let onAccent = NSColor(name: "calslide.onAccent") { appearance in
        let c = AccentState.shared.resolved
        return isDark(appearance) ? c.onAccent.dark : c.onAccent.light
    }
    /// The accent as small text on the canvas (≥ 4.5:1; `AccentChoice.textColors`).
    static let accentText = NSColor(name: "calslide.accentText") { appearance in
        let c = AccentState.shared.resolved
        return isDark(appearance) ? c.text.dark : c.text.light
    }
    static let accentSoft = NSColor(name: "calslide.accentSoft") { appearance in
        let c = AccentState.shared.resolved
        return isDark(appearance) ? c.soft.dark : c.soft.light
    }
    /// The accent wash a custom or system accent derives `accentSoft` from (teal's pair is hand-picked).
    static func accentSoftAlpha(dark: Bool) -> CGFloat { dark ? 0.2 : 0.14 }
    /// Today's background: the accent at this alpha over the canvas (pre-composited, opaque).
    static func todayWashAlpha(dark: Bool) -> CGFloat { dark ? 0.14 : 0.07 }

    /// Makes `choice` the accent every token above resolves to (Prefs calls it when `calslide.accent` loads
    /// or changes).
    static func setAccent(_ choice: AccentChoice) {
        AccentState.shared.set(choice)
    }

    static var accentChoice: AccentChoice { AccentState.shared.choice }
    /// The now line and the overlap dot.
    static let now = dynamic(light: 0xE5484D, dark: 0xFF6B6F)
    /// Days-off column wash and the hours outside working time (Light is a step stronger so the work hours
    /// stand out against it).
    static let weekend = NSColor(name: "calslide.weekend") { appearance in
        isDark(appearance) ? NSColor(white: 1, alpha: 0.03) : NSColor(white: 0, alpha: 0.05)
    }

    /// A highlight preset's colour (chosen for ≥ 3:1 against the canvas in both appearances, as marks need). The
    /// tint, the label pill and the year band are all made from it.
    static func highlightColor(_ color: HighlightColor, dark: Bool) -> NSColor {
        let pair: (UInt32, UInt32)
        switch color {
        case .red: pair = (0xD32F2F, 0xFF6B6B)
        case .orange: pair = (0xC25100, 0xFFA040)
        case .yellow: pair = (0x9A6B00, 0xFFD54F)
        case .green: pair = (0x2E7D32, 0x66BB6A)
        case .teal: pair = (0x00796B, 0x4DB6AC)
        case .blue: pair = (0x1976D2, 0x64B5F6)
        case .purple: pair = (0x7B1FA2, 0xBA68C8)
        case .pink: pair = (0xC2185B, 0xF06292)
        case .gray: pair = (0x757575, 0x9E9E9E)
        }
        return rgb(dark ? pair.1 : pair.0)
    }

    /// Hovered row in the day summary list, and the wash behind a highlight's pill there.
    static let hoverRowAlpha: CGFloat = 0.12
    static let pillWashAlpha: CGFloat = 0.18
    /// The day summary ribbon's off hours: a wash over the sheet's background, darker than the working-hours
    /// band (`card`) in both appearances.
    static let ribbonOff = NSColor(name: "calslide.ribbonOff") { appearance in
        let base = NSColor.windowBackgroundColor
        let wash = isDark(appearance) ? NSColor(white: 0, alpha: 0.25) : NSColor(white: 0, alpha: 0.05)
        var out = base
        appearance.performAsCurrentDrawingAppearance {
            out = NSColor(cgColor: over(wash.cgColor, base.cgColor)) ?? base
        }
        return out
    }
    /// Secondary text in the day summary (captions, times, free rows, hour labels): the system secondary label made
    /// opaque enough to read at 4.5:1 on every surface the sheet puts text on (its background, the list, the
    /// card, the ribbon's bands, a hovered row). The system's own light secondary is ~3.9:1.
    static let summaryText = NSColor(name: "calslide.summaryText") { appearance in
        var out = NSColor.secondaryLabelColor
        appearance.performAsCurrentDrawingAppearance { out = readableText(.secondaryLabelColor, on: summarySurfaces(appearance)) }
        return out
    }

    /// The surfaces text sits on in the day summary, resolved under `appearance` (call inside its drawing context).
    static func summarySurfaces(_ appearance: NSAppearance) -> [NSColor] {
        var surfaces: [NSColor] = []
        appearance.performAsCurrentDrawingAppearance {
            let bases = [textBackgroundColor(), NSColor.windowBackgroundColor, card, ribbonOff]
                .compactMap { $0.usingColorSpace(.sRGB) }
            let hover = NSColor.selectedContentBackgroundColor.usingColorSpace(.sRGB) ?? .gray
            surfaces = bases + bases.map { AccentChoice.mix(hover, over: $0, alpha: hoverRowAlpha) }
        }
        return surfaces
    }

    private static func textBackgroundColor() -> NSColor { canvas }

    /// A block on the day summary's ribbon: the calendar colour at this strength.
    static let ribbonBlockAlpha: CGFloat = 0.8
    /// A hovered block's outline width, and the room an hour label keeps from the ribbon's top and bottom.
    static let ribbonHoverOutline: CGFloat = 1.5
    static let ribbonLabelHeight: CGFloat = 12
    static let ribbonMinBlockWidth: CGFloat = 2
    /// The day summary's stat numbers shrink to at most this fraction before truncating.
    static let statMinScale: CGFloat = 0.7

    /// A highlighted day's tint: the colour at this alpha over the day's surface (pre-composited, opaque).
    static func highlightTintAlpha(dark: Bool) -> CGFloat { dark ? 0.12 : 0.08 }
    /// The wash behind a highlighted day's bar in the year band.
    static func highlightBandAlpha(dark: Bool) -> CGFloat { dark ? 0.30 : 0.22 }

    /// The canvas behind the day columns.
    static let canvas = NSColor.textBackgroundColor
    /// The open day's agenda card (with a separator stroke).
    static let card = NSColor.controlBackgroundColor

    /// An event's fill: its calendar colour as a tint, stronger in dark mode so it stays visible. (The canvas
    /// composites it over the canvas into an opaque colour: `EventPaint`.)
    static func eventFill(_ color: NSColor) -> NSColor {
        NSColor(name: nil) { appearance in
            color.withAlphaComponent(eventFillAlpha(dark: isDark(appearance)))
        }
    }

    /// Canvas text in a secondary or tertiary role: the system colour `base`, made just opaque enough to read
    /// at `AccentChoice.textContrast` (4.5:1) on every surface it can sit on (the canvas, the weekend wash,
    /// today's background, the card). The system's own tertiary (≈ 1.9:1) and light secondary (≈ 3.9:1) are
    /// too faint for text on the canvas.
    static func readableText(_ base: NSColor, on surfaces: [NSColor]) -> NSColor {
        let c = base.usingColorSpace(.sRGB) ?? base
        let solid = NSColor(srgbRed: c.redComponent, green: c.greenComponent, blue: c.blueComponent, alpha: 1)
        var alpha = c.alphaComponent
        while alpha < 1, surfaces.contains(where: {
            AccentChoice.contrast(AccentChoice.mix(solid, over: $0, alpha: alpha), $0) < AccentChoice.textContrast
        }) {
            alpha = min(alpha + Self.textAlphaStep, 1)
        }
        return solid.withAlphaComponent(alpha)
    }

    static let textAlphaStep: CGFloat = 0.01

    /// The surfaces a faded Tiles day outside the month can put text on: each surface with the darkest and the
    /// lightest possible event fill (black or white tint, composited over the canvas) faded on top of it, so
    /// `readableText` over them holds for any calendar colour.
    static func outsideSurfaces(_ surfaces: [NSColor], canvas: NSColor, dark: Bool) -> [NSColor] {
        let extremes = [NSColor.black, NSColor.white].map {
            AccentChoice.mix($0, over: canvas, alpha: eventFillAlpha(dark: dark))
        }
        return surfaces.flatMap { surface in extremes.map { AccentChoice.mix($0, over: surface, alpha: Tiles.outsideAlpha) } }
    }

    /// The canvas colour in light and dark, for colours pre-composited over it (event fills).
    @MainActor static var canvasColors: (light: CGColor, dark: CGColor) {
        func resolved(_ name: NSAppearance.Name) -> CGColor {
            var color = canvas.cgColor
            NSAppearance(named: name)?.performAsCurrentDrawingAppearance { color = canvas.cgColor }
            return color
        }
        return (resolved(.aqua), resolved(.darkAqua))
    }

    /// `top` composited over the opaque `bottom`, as one opaque colour: filling a translucent wash over
    /// full-height columns every frame costs more than everything else the canvas draws, and a translucent
    /// event fill takes on the hue of whatever wash is under it.
    static func over(_ top: CGColor, _ bottom: CGColor) -> CGColor {
        guard let space = CGColorSpace(name: CGColorSpace.sRGB),
              let t = top.converted(to: space, intent: .defaultIntent, options: nil)?.components, t.count == 4,
              let b = bottom.converted(to: space, intent: .defaultIntent, options: nil)?.components, b.count == 4
        else { return top }
        let a = t[3]
        return CGColor(srgbRed: t[0] * a + b[0] * (1 - a), green: t[1] * a + b[1] * (1 - a),
                       blue: t[2] * a + b[2] * (1 - a), alpha: 1)
    }

    /// Secondary text on the canvas in SwiftUI (the access states): `readableText` on the canvas, per appearance.
    static let secondaryText = NSColor(name: "calslide.secondaryText") { appearance in
        var color = NSColor.secondaryLabelColor
        appearance.performAsCurrentDrawingAppearance {
            color = readableText(.secondaryLabelColor, on: [canvas.usingColorSpace(.sRGB) ?? canvas])
        }
        return color
    }

    /// Alpha of `eventFill` (the canvas resolves calendar colours itself, per frame).
    static func eventFillAlpha(dark: Bool) -> CGFloat { dark ? 0.34 : 0.18 }
    /// A done task keeps this share of an event's fill, tick and stripe strength: visibly paler, still there.
    static let doneEmphasis: CGFloat = 0.45

    /// The surfaces a done task's title can sit on: the darkest and the lightest possible dimmed fill over the
    /// canvas (any calendar colour lands between them), so text readable on both is readable on all.
    static func doneSurfaces(on surfaces: [NSColor], dark: Bool) -> [NSColor] {
        surfaces.flatMap { surface in
            [NSColor.black, NSColor.white].map {
                AccentChoice.mix($0, over: surface, alpha: eventFillAlpha(dark: dark) * doneEmphasis)
            }
        }
    }
    /// Alpha of a narrow event drawn as a tick in time-slot mode (stacked ticks are solid).
    static func eventTickAlpha(dark: Bool) -> CGFloat { dark ? 0.75 : 0.6 }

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
        static let densityBar: CGFloat = 1
    }

    enum Size {
        static let overview: CGFloat = 46
        static let header: CGFloat = 50
        /// Unified title bar + toolbar above the content (snapshots render the content area only).
        static let toolbar: CGFloat = 52
        static let allDayRow: CGFloat = 17
        static let allDayMaxRows = 3
        static let allDayBar: CGFloat = 15
        static let stackedRow: CGFloat = 20
        static let stackedRowTitle: CGFloat = 18
        static let stackedTick: CGFloat = 5
        static let agendaRow: CGFloat = 34
        static let openDay: CGFloat = 250
        static let eventStripe: CGFloat = 3
        static let overlapDot: CGFloat = 3
        static let spanOutlineWidth: CGFloat = 1.5
        /// Today's border around its column (Timeline) or tile (Tiles); drawn on columns at least
        /// `Header.compactMin` wide (narrower ones mark today in the header only).
        static let todayBorder: CGFloat = 1.5
        /// The hour-range handles in the hour gutter (time slots on): a capsule this size…
        static let hourHandle = CGSize(width: 28, height: 6)
        /// …shown while the pointer is in the hour gutter: the Timeline's own column for the hours, this wide,
        /// before the first day (in Tiles, this much of the open tile's leading edge), over the hour range.
        static let hourGutter: CGFloat = 44
        static let nowLine: CGFloat = 2
        static let nowDot: CGFloat = 4
        static let gridLine: CGFloat = 1
        /// Padding above/below the event area.
        static let contentInset: CGFloat = 6
        /// The open-day card's inset from its column (x) and from the canvas edges (y).
        static let cardInset = CGSize(width: 2, height: 4)
        /// Height of the strip at the pointer that the hover card points at.
        static let hoverAnchor: CGFloat = 20
        /// Width of the Click-mode hover card and the details popover.
        static let hoverCard: CGFloat = 260
        static let detailPopover: CGFloat = 320
        /// The highlight editor popover.
        static let highlightEditor: CGFloat = 300
        /// The day summary sheet, its hour ribbon (width, hour-label column, least block height) and stat cells.
        static let daySummary = CGSize(width: 640, height: 540)
        static let ribbonWidth: CGFloat = 104
        static let ribbonLabel: CGFloat = 34
        static let ribbonMinBlock: CGFloat = 4
        /// Settings → Highlights: the list's least height.
        static let highlightList: CGFloat = 180
        static let detailNotesMaxLines = 8
        /// Events listed in a hover card before "N more".
        static let hoverCardMaxEvents = 9
        static let calendarSwatch: CGFloat = 8
        /// Settings → Appearance: an accent swatch, and the dot marking the chosen one.
        static let accentSwatch: CGFloat = 18
        static let accentSwatchDot: CGFloat = 6
        /// The column the access states (no access yet, denied, no calendars) are written in.
        static let statePanel: CGFloat = 380
        static let windowDefault = CGSize(width: 1180, height: 720)
        static let windowMinimum = CGSize(width: 720, height: 480)
    }

    /// The 50 pt day header: tiers by column width, then positions (baselines and tops from its top edge).
    enum Header {
        /// Full tier: weekday + title3 date. Wide (`DetailLevel.full`) adds the short weekday name,
        /// `weekdayMonthMin` adds the month.
        static let fullMin: CGFloat = 24
        static let shortWeekdayMin: CGFloat = 44
        static let weekdayMonthMin: CGFloat = 176
        /// Compact tier: letter + caption date. Below it, sparse labels on month starts and week starts.
        static let compactMin: CGFloat = 15
        static let sparseGap: CGFloat = 32
        static let sparseLabelMaxWidth: CGFloat = 80
        static let monthLabelMaxWidth: CGFloat = 64
        static let weekLabelMaxWidth: CGFloat = 40
        /// Text inset from the column's leading edge (full tier); compact and sparse tiers use `tightInset`.
        static let textInset: CGFloat = 8
        static let tightInset: CGFloat = 2
        static let weekdayBaseline: CGFloat = 16
        static let dateBaseline: CGFloat = 38
        static let badgeTop: CGFloat = 20
        /// Today's date badge: at least this wide, this tall.
        static let badge = CGSize(width: 24, height: 24)
        static let compactDateBaseline: CGFloat = 37
        static let compactBadgeTop: CGFloat = 25
        static let compactBadgeHeight: CGFloat = 16
        static let compactMonthBaseline: CGFloat = 46
        static let sparseBaseline: CGFloat = 18
        static let sparseWeekBaseline: CGFloat = 42
        /// Today marker under a sparse or density header.
        static let todayBarTop: CGFloat = 26
        static let todayBar: CGFloat = 4
    }

    /// Event rows and blocks (stacked, agenda, time slots, all-day).
    enum Row {
        /// Inset of rows inside their column (ticks and density bars use the full width).
        static let columnInset: CGFloat = 3
        /// Vertical gap between stacked rows, and between stacked ticks.
        static let gap: CGFloat = 2
        static let tickGap: CGFloat = 1
        /// Text starts this far after the stripe; titles start this far after the time.
        static let textInset: CGFloat = 4
        static let timeGap: CGFloat = 8
        /// Room kept at the trailing end: plain, and with an overlap dot.
        static let endInset: CGFloat = 4
        static let dotReserve: CGFloat = 12
        /// The overlap dot's centre from the trailing edge (and from the top of a time-slot block).
        static let dotInset: CGFloat = 6
        /// Narrower rows/blocks get no overlap dot, and no text ("+N more", all-day titles).
        static let dotMinWidth: CGFloat = 16
        static let textMinWidth: CGFloat = 32
        /// A truncated text keeps at least this many characters before its ellipsis, or isn't drawn ("C…" says
        /// nothing; the bar or row alone does).
        static let truncatedMinCharacters = 3
        /// Narrower time-slot ticks can't be clicked (too thin to aim at).
        static let minHitWidth: CGFloat = 6
        /// Top padding of a two-line agenda row.
        static let agendaTop: CGFloat = 4
        /// All-day bars: offset of the first row below the header, and the title's inset.
        static let allDayTop: CGFloat = 2
        static let allDayTextInset: CGFloat = 6
    }

    /// Time-slot mode: blocks by hour, guides and labels.
    enum Slots {
        static let laneGap: CGFloat = 2
        static let tickInset: CGFloat = 1
        static let minBlock: CGFloat = 16
        static let minTick: CGFloat = 2
        /// In the Timeline, a tick this wide and tall is drawn like a block without text (tinted fill + stripe),
        /// so a month of narrow columns reads as calm tints, not a barcode of solid colour. Thinner or shorter
        /// ticks stay solid (a tint that small would vanish), and so do the Tiles' ticks.
        static let tintedTickMinWidth: CGFloat = 8
        static let tintedTickMinHeight: CGFloat = 8
        /// Blocks this tall get a title, this tall a second line (time · location).
        static let titleMinHeight: CGFloat = 14
        static let detailMinHeight: CGFloat = 28
        static let topPadding: CGFloat = 2
        /// Hour guides every `guideHours`, or `guideHoursShort` when the range is `shortRange` hours or less.
        static let guideHours = 6
        static let guideHoursShort = 3
        static let shortRange = 12
        static let guideDash: [CGFloat] = [2, 4]
        /// An hour label: its height, and in the Timeline's gutter its distance from the gutter's trailing edge.
        static let labelHeight: CGFloat = 12
        static let labelInset: CGFloat = 4
        /// The backdrop behind the open tile's handle hours (they sit over its events).
        static let labelPadding: CGFloat = 4
        static let labelBackdropAlpha: CGFloat = 0.85
    }

    /// Year zoom (`DetailLevel.density`): one bar per day, its height by busy hours.
    enum Density {
        /// Height of a day with `Overview.busyFull` busy hours or more.
        static let fullHeight: CGFloat = 96
        static let minHeight: CGFloat = 2
    }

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
        static let allDayMarkBottom: CGFloat = 2
        static let monthTickInset: CGFloat = 2
        static let labelInset: CGFloat = 4
        /// Month labels may use about this many days of width.
        static let monthLabelDays: CGFloat = 28
        static let nowTick: CGFloat = 1.5
        /// The solid cap on a highlighted day in the band.
        static let highlightCap: CGFloat = 2
    }

    /// Tiles: one month as weeks × 7 under a strip of weekday names.
    enum Tiles {
        /// The weekday names above the grid.
        static let weekdayHeader: CGFloat = 24
        static let weekdayBaseline: CGFloat = 16
        /// The open (hovered or clicked) tile's row and column target this many times their even size.
        static let openScale: Double = 1.7
        /// The date line at the top of a tile: its height, the date's baseline and inset, today's badge.
        static let dateLine: CGFloat = 26
        static let dateBaseline: CGFloat = 18
        static let dateInset: CGFloat = 6
        static let badgeTop: CGFloat = 3
        static let badge = CGSize(width: 22, height: 22)
        /// All-day rows a tile keeps room for (the open tile shows all of `Size.allDayMaxRows`).
        static let allDayMaxRows = 2
        /// Days outside the month: their content at this opacity (the date is tertiary).
        static let outsideAlpha: CGFloat = 0.45
        /// Time slots in the open tile: the hour rail's width and the gap before the labels beside it.
        static let slotRail: CGFloat = 6
        static let slotLabelGap: CGFloat = 6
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

    /// The handle's grab area reaches this far beyond the capsule, so a 6 pt capsule is easy to catch.
    static let hourHandleSlop = CGSize(width: Space.xs, height: Space.s)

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

/// The current accent, readable from any thread (dynamic colours resolve wherever AppKit draws).
final class AccentState: @unchecked Sendable {
    static let shared = AccentState()

    struct Resolved {
        let accent: (light: NSColor, dark: NSColor)
        let onAccent: (light: NSColor, dark: NSColor)
        let soft: (light: NSColor, dark: NSColor)
        let text: (light: NSColor, dark: NSColor)

        init(_ choice: AccentChoice) {
            accent = choice.colors()
            text = choice.textColors()
            onAccent = choice.onAccent()
            soft = choice.soft()
        }
    }

    private let lock = NSLock()
    private var current: (choice: AccentChoice, resolved: Resolved) = (.teal, Resolved(.teal))

    var choice: AccentChoice { lock.withLock { current.choice } }
    var resolved: Resolved { lock.withLock { current.resolved } }

    /// Resolving happens here, once per change, not each time a colour resolves.
    func set(_ choice: AccentChoice) {
        let resolved = Resolved(choice)
        lock.withLock { current = (choice, resolved) }
    }

    /// `system` follows the system accent: re-resolve it when the user changes it in System Settings.
    func refreshSystem() {
        let choice = self.choice
        if choice == .system { set(choice) }
    }
}
