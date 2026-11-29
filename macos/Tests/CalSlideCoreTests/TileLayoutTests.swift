import XCTest
@testable import CalSlideCore

final class TileLayoutTests: XCTestCase {
    func testMonthGridDecember2026() {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = TimeZone(identifier: "UTC")!
        cal.firstWeekday = 2
        let ix = DayIndexer(calendar: cal)
        let dec10 = ix.index(of: cal.date(from: DateComponents(year: 2026, month: 12, day: 10))!)
        let g = MonthGrid.make(containing: dec10, indexer: ix)
        XCTAssertEqual(g.weeks.count, 5)
        XCTAssertTrue(g.weeks.allSatisfy { $0.count == 7 })
        let c = ix.components(g.weeks[0][0])
        XCTAssertEqual([c.year, c.month, c.day], [2026, 11, 30])
        let tiles = TileLayout.tiles(grid: g, size: CGSize(width: 700, height: 500), focus: nil,
                                     progress: 0, openScale: 2, interaction: .slide)
        XCTAssertFalse(tiles[0].inMonth)
        XCTAssertTrue(tiles[1].inMonth)
        XCTAssertEqual(tiles.count, 35)
    }

    func testTileSlideGrowsRowAndColumn() {
        let weeks = (0..<5).map { r in (0..<7).map { r * 7 + $0 } }
        let g = MonthGrid(month: DateComponents(year: 2026, month: 12), weeks: weeks, monthDays: 0...34)
        let size = CGSize(width: 700, height: 500)
        for i in [Interaction.slide, .click] {
            let t = TileLayout.tiles(grid: g, size: size, focus: (row: 2, col: 3), progress: 1,
                                     openScale: 2, interaction: i)
            let f = t.first { $0.row == 2 && $0.col == 3 }!
            XCTAssertTrue(t.filter { $0.row == 2 }.allSatisfy { $0.rect.width <= f.rect.width + 1e-9 })
            XCTAssertTrue(t.filter { $0.col == 3 }.allSatisfy { $0.rect.height <= f.rect.height + 1e-9 })
            XCTAssertGreaterThan(f.rect.width, 100)
            XCTAssertGreaterThan(f.rect.height, 100)
            XCTAssertEqual(t.map { $0.rect.width * $0.rect.height }.reduce(0, +), 700 * 500, accuracy: 0.01)
            XCTAssertEqual(t.filter { $0.row == 0 }.map(\.rect.width).reduce(0, +), 700, accuracy: 0.01)
            XCTAssertEqual(t.filter { $0.col == 0 }.map(\.rect.height).reduce(0, +), 500, accuracy: 0.01)
            let u = t.map(\.rect).reduce(CGRect.null) { $0.union($1) }
            XCTAssertEqual(u.minX, 0, accuracy: 1e-6); XCTAssertEqual(u.minY, 0, accuracy: 1e-6)
            XCTAssertEqual(u.width, 700, accuracy: 1e-6); XCTAssertEqual(u.height, 500, accuracy: 1e-6)
        }
    }
}
