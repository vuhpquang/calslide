import XCTest
@testable import CalSlideCore

final class ColumnLayoutTests: XCTestCase {
    private let span = TimeSpan(start: 1000, dayCount: 30)

    private func cols(_ span: TimeSpan, focus: Double?, progress: Double, open: Double = 260,
                      _ i: Interaction, width: Double = 1200) -> [Column] {
        ColumnLayout.columns(span: span, width: width, focus: focus, progress: progress,
                             openWidth: open, interaction: i)
    }

    /// Sum of the on-screen parts (a partial first/last day only shows its visible fraction).
    private func visibleSum(_ c: [Column], span: TimeSpan) -> Double {
        c.reduce(0) { acc, col in
            let vis = min(Double(col.day + 1), span.end) - max(Double(col.day), span.start)
            return acc + col.width * vis
        }
    }

    func testUniformWhenNoFocus() {
        let c = cols(span, focus: nil, progress: 1, .slide)
        XCTAssertEqual(c.count, 30)
        for (i, col) in c.enumerated() {
            XCTAssertEqual(col.day, 1000 + i)
            XCTAssertEqual(col.width, 40, accuracy: 1e-9)
            XCTAssertEqual(col.x, 40 * Double(i), accuracy: 1e-9)
        }
    }

    func testWidthsAlwaysSumToWidth() {
        for f in [0.2, 15.5, 29.9] {
            for p in [0.0, 0.3, 1.0] {
                for i in [Interaction.slide, .click] {
                    for s in [span, TimeSpan(start: 1000.4, dayCount: 30)] {
                        let c = cols(s, focus: s.start + f, progress: p, i)
                        XCTAssertEqual(visibleSum(c, span: s), 1200, accuracy: 0.01, "f \(f) p \(p) \(i)")
                    }
                }
            }
        }
    }

    func testSlideOpensFocusToOpenWidth() {
        let c = cols(span, focus: 1015.5, progress: 1, .slide)
        let w = Dictionary(uniqueKeysWithValues: c.map { ($0.day, $0.width) })
        XCTAssertEqual(w[1015]!, 260, accuracy: 0.5)
        // Strictly decreasing while the falloff is measurable, never increasing in the flat tail.
        for d in 1015..<1029 { XCTAssertLessThanOrEqual(w[d + 1]!, w[d]!) }
        for d in stride(from: 1015, to: 1001, by: -1) { XCTAssertLessThanOrEqual(w[d - 1]!, w[d]!) }
        for d in 1015..<1019 { XCTAssertLessThan(w[d + 1]!, w[d]!) }
        for d in stride(from: 1015, to: 1011, by: -1) { XCTAssertLessThan(w[d - 1]!, w[d]!) }
    }

    func testClickOpensOnlyFocusDay() {
        let c = cols(span, focus: 1015, progress: 1, .click)
        for col in c {
            if col.day == 1015 { XCTAssertEqual(col.width, 260, accuracy: 0.5) }
            else { XCTAssertEqual(col.width, c.first { $0.day != 1015 }!.width, accuracy: 1e-9) }
        }
    }

    func testProgressZeroIsUniform() {
        let a = cols(span, focus: 1015.5, progress: 0, .slide)
        XCTAssertEqual(a, cols(span, focus: nil, progress: 0, .slide))
    }

    func testNoExpansionWhenAlreadyWide() {
        let s = TimeSpan(start: 1000, dayCount: 7)
        let c = cols(s, focus: 1003.5, progress: 1, .slide, width: 2100)
        XCTAssertEqual(c.count, 7)
        for col in c { XCTAssertEqual(col.width, 300, accuracy: 1e-9) }
    }

    func testPartialFirstDayExtendsOffLeft() {
        let s = TimeSpan(start: 1000.5, dayCount: 30)
        let c = cols(s, focus: nil, progress: 0, .slide)
        XCTAssertEqual(c.count, 31)
        XCTAssertEqual(c[0].x, -(c[0].width * 0.5), accuracy: 1e-9)
    }
}
