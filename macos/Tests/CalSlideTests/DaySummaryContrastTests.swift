import AppKit
import XCTest
@testable import CalSlide

@MainActor
final class DaySummaryContrastTests: XCTestCase {
    /// Captions, times, "Free" rows and hour labels use `Theme.summaryText`: ≥ 4.5:1 on every surface the sheet
    /// puts text on, in both appearances (the system's secondary label is ~3.9:1 in Light).
    func testSummaryTextReadsOnEverySurfaceInBothAppearances() {
        for name in [NSAppearance.Name.aqua, .darkAqua] {
            let appearance = NSAppearance(named: name)!
            var text = NSColor.clear
            appearance.performAsCurrentDrawingAppearance { text = Theme.summaryText.usingColorSpace(.sRGB) ?? .gray }
            let surfaces = Theme.summarySurfaces(appearance)
            XCTAssertGreaterThanOrEqual(surfaces.count, 8)
            let solid = NSColor(srgbRed: text.redComponent, green: text.greenComponent, blue: text.blueComponent, alpha: 1)
            for surface in surfaces {
                let shown = AccentChoice.mix(solid, over: surface, alpha: text.alphaComponent)
                XCTAssertGreaterThanOrEqual(AccentChoice.contrast(shown, surface), AccentChoice.textContrast,
                                            "\(name.rawValue) on \(surface)")
            }
        }
    }
}
