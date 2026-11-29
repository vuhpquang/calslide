// DesignSystem/AccentChoice.swift — the accent the owner picks (spec goal 15): a preset, a custom colour or
// the system accent; teal by default. Stored as `calslide.accent`: a preset id (`teal`, `blue`, `indigo`,
// `orange`, `pink`, `graphite`, `system`) or `custom:#RRGGBB` — a file format, never renamed.
// Every choice has a light and a dark value. Presets carry hand-picked pairs (teal = DESIGN.md's); a custom
// colour is the light value as picked, darkened only if it falls under 3:1 on the light canvas, and its dark
// value is the same hue raised in lightness until it reaches 3:1 on the dark canvas.
import AppKit
import SwiftUI

enum AccentChoice: Equatable, Hashable, Sendable {
    case teal, blue, indigo, orange, pink, graphite
    case system
    /// 0xRRGGBB as picked.
    case custom(UInt32)

    static let presets: [AccentChoice] = [.teal, .blue, .indigo, .orange, .pink, .graphite]

    /// The canvases the accent sits on (`NSColor.textBackgroundColor`), for the contrast rule.
    static let lightBackground = rgb(0xFFFFFF)
    static let darkBackground = rgb(0x1E1E1E)
    /// Icons and large text against their background (`.claude/rules/design.md`).
    static let minimumContrast: CGFloat = 3
    /// Small text against its background.
    static let textContrast: CGFloat = 4.5

    static func parse(_ raw: String) -> AccentChoice {
        if let preset = presets.first(where: { $0.rawValue == raw }) { return preset }
        if raw == "system" { return .system }
        let prefix = "custom:#"
        guard raw.hasPrefix(prefix) else { return .teal }
        let hex = raw.dropFirst(prefix.count)
        guard hex.count == 6, hex.allSatisfy(\.isHexDigit), let value = UInt32(hex, radix: 16) else { return .teal }
        return .custom(value)
    }

    var rawValue: String {
        switch self {
        case .teal: "teal"
        case .blue: "blue"
        case .indigo: "indigo"
        case .orange: "orange"
        case .pink: "pink"
        case .graphite: "graphite"
        case .system: "system"
        case .custom(let hex): "custom:#" + String(format: "%06X", hex & 0xFFFFFF)
        }
    }

    var title: String {
        switch self {
        case .teal: String(localized: "Teal")
        case .blue: String(localized: "Blue")
        case .indigo: String(localized: "Indigo")
        case .orange: String(localized: "Orange")
        case .pink: String(localized: "Pink")
        case .graphite: String(localized: "Graphite")
        case .system: String(localized: "System accent color")
        case .custom: String(localized: "Custom")
        }
    }

    /// Hand-picked (light, dark, text on light, text on dark) per preset.
    private var preset: (light: UInt32, dark: UInt32, onLight: UInt32, onDark: UInt32)? {
        switch self {
        case .teal: (0x0F7C74, 0x3CC4B4, 0xFFFFFF, 0x06201D)
        case .blue: (0x1D63C4, 0x5AA2FF, 0xFFFFFF, 0x061A33)
        case .indigo: (0x4B45C2, 0x9590FF, 0xFFFFFF, 0x110F33)
        case .orange: (0xB04A0A, 0xFF9A4D, 0xFFFFFF, 0x2B1300)
        case .pink: (0xB82C66, 0xFF7AAE, 0xFFFFFF, 0x33061A)
        case .graphite: (0x5B636D, 0xA7AFB9, 0xFFFFFF, 0x15181B)
        case .system, .custom: nil
        }
    }

    /// The accent in light and dark appearance. `system` resolves `controlAccentColor` under each.
    func colors() -> (light: NSColor, dark: NSColor) {
        if let preset { return (Self.rgb(preset.light), Self.rgb(preset.dark)) }
        switch self {
        case .custom(let hex):
            let picked = Self.rgb(hex)
            return (Self.adjusted(picked, against: Self.lightBackground, lighter: false),
                    Self.adjusted(picked, against: Self.darkBackground, lighter: true))
        default:
            return (Self.resolve(.controlAccentColor, dark: false), Self.resolve(.controlAccentColor, dark: true))
        }
    }

    /// The accent as small text on the canvas (hour-handle labels, today's date without its badge): the accent,
    /// moved in lightness until it reaches `textContrast` (unchanged when it already does).
    func textColors() -> (light: NSColor, dark: NSColor) {
        let c = colors()
        return (Self.adjusted(c.light, against: Self.lightBackground, lighter: false, target: Self.textContrast),
                Self.adjusted(c.dark, against: Self.darkBackground, lighter: true, target: Self.textContrast))
    }

    /// Text and glyphs drawn on the accent (today's date on its badge).
    func onAccent() -> (light: NSColor, dark: NSColor) {
        if let preset { return (Self.rgb(preset.onLight), Self.rgb(preset.onDark)) }
        let c = colors()
        return (Self.readable(on: c.light), Self.readable(on: c.dark))
    }

    /// A soft wash of the accent over each canvas (opaque). Teal keeps DESIGN.md's pair.
    func soft() -> (light: NSColor, dark: NSColor) {
        if self == .teal { return (Self.rgb(0xDCEFEC), Self.rgb(0x173A36)) }
        let c = colors()
        return (Self.mix(c.light, over: Self.lightBackground, alpha: Theme.accentSoftAlpha(dark: false)),
                Self.mix(c.dark, over: Self.darkBackground, alpha: Theme.accentSoftAlpha(dark: true)))
    }

    /// The accent as one appearance-aware colour (SwiftUI tints, swatches).
    var nsColor: NSColor {
        let c = colors()
        return NSColor(name: nil) { Theme.isDark($0) ? c.dark : c.light }
    }

    var color: Color { Color(nsColor: nsColor) }

    // MARK: Colour maths (sRGB)

    static func rgb(_ hex: UInt32) -> NSColor {
        NSColor(srgbRed: CGFloat((hex >> 16) & 0xFF) / 255, green: CGFloat((hex >> 8) & 0xFF) / 255,
                blue: CGFloat(hex & 0xFF) / 255, alpha: 1)
    }

    /// 0xRRGGBB of a colour (resolved under the current drawing appearance).
    static func hex(_ color: NSColor) -> UInt32 {
        let c = components(color)
        func byte(_ v: CGFloat) -> UInt32 { UInt32((min(max(v, 0), 1) * 255).rounded()) }
        return byte(c.r) << 16 | byte(c.g) << 8 | byte(c.b)
    }

    static func components(_ color: NSColor) -> (r: CGFloat, g: CGFloat, b: CGFloat) {
        let c = color.usingColorSpace(.sRGB) ?? color.usingColorSpace(.deviceRGB) ?? .black
        return (c.redComponent, c.greenComponent, c.blueComponent)
    }

    /// WCAG relative luminance.
    static func luminance(_ color: NSColor) -> CGFloat {
        let c = components(color)
        func linear(_ v: CGFloat) -> CGFloat { v <= 0.03928 ? v / 12.92 : pow((v + 0.055) / 1.055, 2.4) }
        return 0.2126 * linear(c.r) + 0.7152 * linear(c.g) + 0.0722 * linear(c.b)
    }

    /// WCAG contrast ratio (1…21).
    static func contrast(_ a: NSColor, _ b: NSColor) -> CGFloat {
        let la = luminance(a), lb = luminance(b)
        return (max(la, lb) + 0.05) / (min(la, lb) + 0.05)
    }

    /// `color` moved in lightness (same hue and saturation) until it reaches `target` on `background`;
    /// unchanged when it already does.
    static func adjusted(_ color: NSColor, against background: NSColor, lighter: Bool,
                         target: CGFloat = minimumContrast) -> NSColor {
        guard contrast(color, background) < target else { return color }
        let c = color.usingColorSpace(.sRGB) ?? color
        var h: CGFloat = 0, s: CGFloat = 0, l: CGFloat = 0
        hsl(c, &h, &s, &l)
        var candidate = c
        for _ in 0..<100 {
            l = lighter ? min(l + 0.01, 1) : max(l - 0.01, 0)
            candidate = fromHSL(h, s, l)
            if contrast(candidate, background) >= target || l == 0 || l == 1 { break }
        }
        return candidate
    }

    /// White or near-black, whichever reads better on `color`.
    static func readable(on color: NSColor) -> NSColor {
        let white = rgb(0xFFFFFF), ink = rgb(0x111111)
        return contrast(white, color) >= contrast(ink, color) ? white : ink
    }

    /// `top` at `alpha` over the opaque `bottom`, as one opaque colour.
    static func mix(_ top: NSColor, over bottom: NSColor, alpha: CGFloat) -> NSColor {
        let t = components(top), b = components(bottom)
        return NSColor(srgbRed: t.r * alpha + b.r * (1 - alpha), green: t.g * alpha + b.g * (1 - alpha),
                       blue: t.b * alpha + b.b * (1 - alpha), alpha: 1)
    }

    private static func resolve(_ color: NSColor, dark: Bool) -> NSColor {
        var out = color
        NSAppearance(named: dark ? .darkAqua : .aqua)?.performAsCurrentDrawingAppearance {
            out = color.usingColorSpace(.sRGB) ?? color
        }
        return out
    }

    private static func hsl(_ c: NSColor, _ h: inout CGFloat, _ s: inout CGFloat, _ l: inout CGFloat) {
        let (r, g, b) = components(c)
        let maxV = max(r, g, b), minV = min(r, g, b)
        l = (maxV + minV) / 2
        let d = maxV - minV
        guard d > 0 else { h = 0; s = 0; return }
        s = l > 0.5 ? d / (2 - maxV - minV) : d / (maxV + minV)
        switch maxV {
        case r: h = (g - b) / d + (g < b ? 6 : 0)
        case g: h = (b - r) / d + 2
        default: h = (r - g) / d + 4
        }
        h /= 6
    }

    private static func fromHSL(_ h: CGFloat, _ s: CGFloat, _ l: CGFloat) -> NSColor {
        guard s > 0 else { return NSColor(srgbRed: l, green: l, blue: l, alpha: 1) }
        let q = l < 0.5 ? l * (1 + s) : l + s - l * s
        let p = 2 * l - q
        func channel(_ t0: CGFloat) -> CGFloat {
            var t = t0
            if t < 0 { t += 1 }
            if t > 1 { t -= 1 }
            if t < 1 / 6 { return p + (q - p) * 6 * t }
            if t < 1 / 2 { return q }
            if t < 2 / 3 { return p + (q - p) * (2 / 3 - t) * 6 }
            return p
        }
        return NSColor(srgbRed: channel(h + 1 / 3), green: channel(h), blue: channel(h - 1 / 3), alpha: 1)
    }
}
