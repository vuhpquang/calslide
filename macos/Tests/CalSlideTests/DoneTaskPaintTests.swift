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

    func testDoneTitleIsReadableOnItsDimmedFillInLightAndDark() {
        for name in [NSAppearance.Name.aqua, .darkAqua] {
            let p = TimelinePalette.resolve(for: NSAppearance(named: name)!)
            let text = ns(p.doneText)
            let solid = NSColor(srgbRed: text.redComponent, green: text.greenComponent, blue: text.blueComponent, alpha: 1)
            for (label, color) in colors {
                let fill = ns(EventPaint(color, emphasis: Theme.doneEmphasis).fill(dark: p.isDark))
                let shown = AccentChoice.mix(solid, over: fill, alpha: text.alphaComponent)
                XCTAssertGreaterThanOrEqual(AccentChoice.contrast(shown, fill), AccentChoice.textContrast,
                                            "\(label) in \(name.rawValue)")
            }
        }
    }

    func testDimmedFillIsPalerAndOpaque() {
        for dark in [false, true] {
            for (label, color) in colors {
                let normal = EventPaint(color), dimmed = EventPaint(color, emphasis: Theme.doneEmphasis)
                XCTAssertEqual(dimmed.fill(dark: dark).alpha, 1, label)
                XCTAssertEqual(dimmed.tick(dark: dark).alpha, normal.tick(dark: dark).alpha * Theme.doneEmphasis,
                               accuracy: 1e-9, label)
                XCTAssertLessThan(dimmed.solid.alpha, normal.solid.alpha, "the edge is lighter too: \(label)")
                let canvas = ns(TimelinePalette.resolve(for: NSAppearance(named: dark ? .darkAqua : .aqua)!).canvas)
                let n = AccentChoice.contrast(ns(normal.fill(dark: dark)), canvas)
                let d = AccentChoice.contrast(ns(dimmed.fill(dark: dark)), canvas)
                XCTAssertLessThanOrEqual(d, n, "dimmed fill is closer to the canvas: \(label) dark=\(dark)")
            }
        }
    }
}
