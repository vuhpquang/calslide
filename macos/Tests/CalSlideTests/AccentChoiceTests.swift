import AppKit
import XCTest
@testable import CalSlide

/// Spec goal 15: the accent is a preset, a custom colour or the system accent; teal by default.
@MainActor
final class AccentChoiceTests: XCTestCase {
    override func tearDown() async throws {
        Theme.setAccent(.teal)
    }

    func testParsesPresets() {
        for (id, choice) in [("teal", AccentChoice.teal), ("blue", .blue), ("indigo", .indigo), ("orange", .orange),
                             ("pink", .pink), ("graphite", .graphite), ("system", .system)] {
            XCTAssertEqual(AccentChoice.parse(id), choice, id)
            XCTAssertEqual(choice.rawValue, id, "stored ids are a file format")
        }
    }

    func testParsesCustomHex() {
        XCTAssertEqual(AccentChoice.parse("custom:#1E90FF"), .custom(0x1E90FF))
        XCTAssertEqual(AccentChoice.parse("custom:#1e90ff"), .custom(0x1E90FF))
        XCTAssertEqual(AccentChoice.custom(0x1E90FF).rawValue, "custom:#1E90FF")
        XCTAssertEqual(AccentChoice.custom(0x00000A).rawValue, "custom:#00000A")
    }

    func testGarbageFallsBackToTeal() {
        for raw in ["", "purple", "custom:", "custom:#12345", "custom:#GGGGGG", "custom:1E90FF", "#1E90FF", "custom:#1E90FF00"] {
            XCTAssertEqual(AccentChoice.parse(raw), .teal, raw)
        }
    }

    func testTealIsTheDesignPair() {
        let c = AccentChoice.teal.colors()
        XCTAssertEqual(AccentChoice.hex(c.light), 0x0F7C74)
        XCTAssertEqual(AccentChoice.hex(c.dark), 0x3CC4B4)
    }

    func testPresetsKeepContrastOnBothBackgrounds() {
        for choice in AccentChoice.presets {
            let c = choice.colors()
            XCTAssertGreaterThanOrEqual(AccentChoice.contrast(c.light, AccentChoice.lightBackground), 3, "\(choice) light")
            XCTAssertGreaterThanOrEqual(AccentChoice.contrast(c.dark, AccentChoice.darkBackground), 3, "\(choice) dark")
            let on = choice.onAccent()
            XCTAssertGreaterThanOrEqual(AccentChoice.contrast(on.light, c.light), 4.5, "\(choice) text on light badge")
            XCTAssertGreaterThanOrEqual(AccentChoice.contrast(on.dark, c.dark), 4.5, "\(choice) text on dark badge")
        }
    }

    func testAccentAsSmallTextReachesFourAndAHalf() {
        for choice in AccentChoice.presets + [.system, .custom(0xFFF2A0), .custom(0x0A1F44), .custom(0x1E90FF)] {
            let t = choice.textColors()
            XCTAssertGreaterThanOrEqual(AccentChoice.contrast(t.light, AccentChoice.lightBackground), 4.5, "\(choice) light")
            XCTAssertGreaterThanOrEqual(AccentChoice.contrast(t.dark, AccentChoice.darkBackground), 4.5, "\(choice) dark")
        }
        // Teal already reads as text: unchanged.
        XCTAssertEqual(AccentChoice.hex(AccentChoice.teal.textColors().light), 0x0F7C74)
    }

    func testCustomDarkIsRaisedToContrastOnTheDarkWindow() {
        let navy: UInt32 = 0x0A1F44
        let c = AccentChoice.custom(navy).colors()
        XCTAssertEqual(AccentChoice.hex(c.light), navy, "the picked colour is the light accent")
        XCTAssertLessThan(AccentChoice.contrast(AccentChoice.rgb(navy), AccentChoice.darkBackground), 3)
        XCTAssertGreaterThanOrEqual(AccentChoice.contrast(c.dark, AccentChoice.darkBackground), 3)
        // Already light enough: kept as is.
        let sky = AccentChoice.custom(0x1E90FF).colors()
        XCTAssertEqual(AccentChoice.hex(sky.dark), 0x1E90FF)
    }

    func testCustomLightIsDarkenedWhenTooPale() {
        let c = AccentChoice.custom(0xFFF2A0).colors()  // pale yellow on white
        XCTAssertGreaterThanOrEqual(AccentChoice.contrast(c.light, AccentChoice.lightBackground), 3)
    }

    func testThemeAccentFollowsTheChoice() {
        Theme.setAccent(.orange)
        let light = NSAppearance(named: .aqua)!
        var resolved: UInt32 = 0
        light.performAsCurrentDrawingAppearance { resolved = AccentChoice.hex(Theme.accent) }
        XCTAssertEqual(resolved, AccentChoice.hex(AccentChoice.orange.colors().light))
        Theme.setAccent(.teal)
        light.performAsCurrentDrawingAppearance { resolved = AccentChoice.hex(Theme.accent) }
        XCTAssertEqual(resolved, 0x0F7C74)
    }

    /// Design check (Task 10): the canvas's secondary and tertiary text read at 4.5:1 on every surface it
    /// sits on, in both appearances and with every preset (today's background follows the accent), and
    /// tertiary stays at most as strong as secondary.
    func testCanvasTextReachesFourAndAHalfOnEverySurface() {
        for choice in AccentChoice.presets {
            Theme.setAccent(choice)
            for name in [NSAppearance.Name.aqua, .darkAqua] {
                let appearance = NSAppearance(named: name)!
                let p = TimelinePalette.resolve(for: appearance)
                let surfaces = [p.canvas, p.weekend, p.todayWash, p.todayWashWeekend, p.card]
                    .compactMap { NSColor(cgColor: $0) }
                for (role, text) in [("secondary", p.secondary), ("tertiary", p.tertiary)] {
                    guard let color = NSColor(cgColor: text) else { return XCTFail("no colour") }
                    for surface in surfaces {
                        let shown = AccentChoice.mix(color.withAlphaComponent(1), over: surface,
                                                     alpha: color.alphaComponent)
                        XCTAssertGreaterThanOrEqual(AccentChoice.contrast(shown, surface), AccentChoice.textContrast,
                                                    "\(role) on \(name.rawValue), \(choice)")
                    }
                }
                XCTAssertLessThanOrEqual(p.tertiary.alpha, p.secondary.alpha, "\(name.rawValue)")
            }
        }
    }

    func testSwiftUISecondaryTextReachesFourAndAHalfOnTheCanvas() {
        for name in [NSAppearance.Name.aqua, .darkAqua] {
            NSAppearance(named: name)!.performAsCurrentDrawingAppearance {
                let canvas = Theme.canvas.usingColorSpace(.sRGB)!
                let text = Theme.secondaryText.usingColorSpace(.sRGB)!
                let shown = AccentChoice.mix(text.withAlphaComponent(1), over: canvas, alpha: text.alphaComponent)
                XCTAssertGreaterThanOrEqual(AccentChoice.contrast(shown, canvas), AccentChoice.textContrast, name.rawValue)
            }
        }
    }

    /// Fix round 1: a Tiles day outside the month fades its content to `outsideAlpha`, but its titles and times
    /// are drawn opaque in `outsideText`, at 4.5:1 over every surface with any calendar's faded fill on it.
    func testOutOfMonthTextReachesFourAndAHalfOverFadedFills() {
        let colors = FixtureSource.calendarInfos.map { NSColor(srgbRed: $0.color.r, green: $0.color.g, blue: $0.color.b, alpha: 1) }
            + [.black, .white]
        for choice in AccentChoice.presets {
            Theme.setAccent(choice)
            for name in [NSAppearance.Name.aqua, .darkAqua] {
                let p = TimelinePalette.resolve(for: NSAppearance(named: name)!)
                let surfaces = [p.canvas, p.weekend, p.todayWash, p.todayWashWeekend, p.card].compactMap { NSColor(cgColor: $0) }
                guard let text = NSColor(cgColor: p.outsideText) else { return XCTFail("no colour") }
                for color in colors {
                    // The fill as drawn: the tint composited over the canvas (opaque), faded over the surface.
                    let paint = EventPaint(color.cgColor)
                    guard let fill = NSColor(cgColor: paint.fill(dark: p.isDark)) else { return XCTFail("no fill") }
                    for surface in surfaces {
                        let behind = AccentChoice.mix(fill, over: surface, alpha: Theme.Tiles.outsideAlpha)
                        let shown = AccentChoice.mix(text.withAlphaComponent(1), over: behind, alpha: text.alphaComponent)
                        XCTAssertGreaterThanOrEqual(AccentChoice.contrast(shown, behind), AccentChoice.textContrast,
                                                    "\(name.rawValue), \(choice), \(color)")
                    }
                }
            }
        }
    }

    /// Fix round 1: event fills are opaque, composited over the canvas, so today's wash doesn't shift their hue.
    func testEventFillIsOpaqueOverTheCanvas() {
        let blue = CGColor(srgbRed: 0x2F / 255, green: 0x7D / 255, blue: 0xF6 / 255, alpha: 1)
        let paint = EventPaint(blue)
        let canvas = Theme.canvasColors
        XCTAssertEqual(paint.fill(dark: false).alpha, 1)
        XCTAssertEqual(paint.fill(dark: true).alpha, 1)
        XCTAssertEqual(paint.fill(dark: false), Theme.over(blue.copy(alpha: Theme.eventFillAlpha(dark: false))!, canvas.light))
        XCTAssertEqual(paint.fill(dark: true), Theme.over(blue.copy(alpha: Theme.eventFillAlpha(dark: true))!, canvas.dark))
    }
}
