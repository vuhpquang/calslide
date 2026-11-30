import AppKit
import XCTest
@testable import CalSlide

@MainActor
final class DoneTaskPaintTests: XCTestCase {
    private let colors: [(String, CGColor)] = [
        ("black", CGColor(srgbRed: 0, green: 0, blue: 0, alpha: 1)),
        ("white", CGColor(srgbRed: 1, green: 1, blue: 1, alpha: 1)),
        ("red", CGColor(srgbRed: 0.9, green: 0.1, blue: 0.1, alpha: 1)),
        ("yellow", CGColor(srgbRed: 1, green: 0.85, blue: 0, alpha: 1)),
        ("blue", CGColor(srgbRed: 0.1, green: 0.3, blue: 1, alpha: 1)),
        ("green", CGColor(srgbRed: 0.1, green: 0.7, blue: 0.3, alpha: 1)),
        ("neutral", CGColor(srgbRed: 0.56, green: 0.56, blue: 0.58, alpha: 1)),
    ]

    private func ns(_ c: CGColor) -> NSColor { NSColor(cgColor: c)!.usingColorSpace(.sRGB)! }

    func testDoneTitleIsReadableOnItsDimmedFillOverEverySurface() {
        for name in [NSAppearance.Name.aqua, .darkAqua] {
            let p = TimelinePalette.resolve(for: NSAppearance(named: name)!)
            let text = ns(p.doneText)
            let solid = NSColor(srgbRed: text.redComponent, green: text.greenComponent, blue: text.blueComponent, alpha: 1)
            XCTAssertGreaterThan(p.surfaces.count, 4, "the canvas, the washes and the highlight tints")
            for surface in p.surfaces {
                for (label, color) in colors {
                    // The translucent fill as it ends up over this surface.
                    let fill = ns(Theme.over(EventPaint(color, emphasis: Theme.doneEmphasis).fill(dark: p.isDark), surface))
                    let shown = AccentChoice.mix(solid, over: fill, alpha: text.alphaComponent)
                    XCTAssertGreaterThanOrEqual(AccentChoice.contrast(shown, fill), AccentChoice.textContrast,
                                                "\(label) in \(name.rawValue)")
                }
            }
        }
    }

    func testDimmedFillIsTranslucentSoItTakesTheSurfaceUnderIt() {
        for dark in [false, true] {
            for (label, color) in colors {
                let normal = EventPaint(color), dimmed = EventPaint(color, emphasis: Theme.doneEmphasis)
                XCTAssertEqual(normal.fill(dark: dark).alpha, 1, label)
                XCTAssertLessThan(dimmed.fill(dark: dark).alpha, 1, label)
                XCTAssertEqual(dimmed.tick(dark: dark).alpha, normal.tick(dark: dark).alpha * Theme.doneEmphasis,
                               accuracy: 1e-9, label)
                XCTAssertLessThan(dimmed.solid.alpha, normal.solid.alpha, "the edge is lighter too: \(label)")
                XCTAssertEqual(dimmed.fill(dark: dark).alpha, Theme.eventFillAlpha(dark: dark) * Theme.doneEmphasis,
                               accuracy: 1e-9, "a translucent tint: it takes the surface under it, \(label)")
            }
        }
    }
}
