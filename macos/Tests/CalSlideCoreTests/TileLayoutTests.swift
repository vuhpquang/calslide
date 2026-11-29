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

    /// The slide's focus glides between tiles: a focus on the line between two tiles opens both equally, and
    /// the grid fills the rect it is given.
    func testTileFocusBetweenTilesInARect() {
        let weeks = (0..<5).map { r in (0..<7).map { r * 7 + $0 } }
        let g = MonthGrid(month: DateComponents(year: 2026, month: 12), weeks: weeks, monthDays: 0...34)
        let rect = CGRect(x: 0, y: 24, width: 700, height: 500)
        let t = TileLayout.tiles(grid: g, in: rect, focus: (x: 3.0, y: 2.5), progress: 1, openScale: 2,
                                 interaction: .slide)
        let a = t.first { $0.row == 2 && $0.col == 2 }!, b = t.first { $0.row == 2 && $0.col == 3 }!
        XCTAssertEqual(a.rect.width, b.rect.width, accuracy: 1e-9)
        XCTAssertGreaterThan(a.rect.width, 100)
        let u = t.map(\.rect).reduce(CGRect.null) { $0.union($1) }
        XCTAssertEqual(u.minY, 24, accuracy: 1e-9)
        XCTAssertEqual(u.maxY, 524, accuracy: 1e-9)
        XCTAssertEqual(u.width, 700, accuracy: 1e-9)
        let same = TileLayout.tiles(grid: g, size: CGSize(width: 700, height: 500), focus: (row: 2, col: 3),
                                    progress: 1, openScale: 2, interaction: .click)
        let moved = TileLayout.tiles(grid: g, in: CGRect(origin: .zero, size: CGSize(width: 700, height: 500)),
                                     focus: (x: 3.5, y: 2.5), progress: 1, openScale: 2, interaction: .click)
        XCTAssertEqual(same, moved)
    }

    func testMonthGridPositionOfADay() {
        let weeks = (0..<5).map { r in (0..<7).map { 100 + r * 7 + $0 } }
        let g = MonthGrid(month: DateComponents(year: 2026, month: 12), weeks: weeks, monthDays: 101...131)
        XCTAssertEqual(g.position(of: 100)?.row, 0)
        XCTAssertEqual(g.position(of: 100)?.col, 0)
        XCTAssertEqual(g.position(of: 117)?.row, 2)
        XCTAssertEqual(g.position(of: 117)?.col, 3)
        XCTAssertNil(g.position(of: 99))
        XCTAssertNil(g.position(of: 135))
    }

    func testMonthGridFirstWeekdayOverride() {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = TimeZone(identifier: "UTC")!
        cal.firstWeekday = 1  // the system says Sunday
        let ix = DayIndexer(calendar: cal)
        let dec10 = ix.index(of: cal.date(from: DateComponents(year: 2026, month: 12, day: 10))!)
        let sunday = MonthGrid.make(containing: dec10, indexer: ix)
        XCTAssertEqual(ix.components(sunday.weeks[0][0]).day, 29, "Sun 29 Nov 2026")
        XCTAssertEqual(ix.components(sunday.weeks[0][0]).weekday, 1)
        let monday = MonthGrid.make(containing: dec10, indexer: ix, firstWeekday: 2)
        XCTAssertEqual(ix.components(monday.weeks[0][0]).day, 30, "Mon 30 Nov 2026")
        XCTAssertEqual(ix.components(monday.weeks[0][0]).weekday, 2)
        let saturday = MonthGrid.make(containing: dec10, indexer: ix, firstWeekday: 7)
        XCTAssertEqual(ix.components(saturday.weeks[0][0]).day, 28, "Sat 28 Nov 2026")
        for grid in [sunday, monday, saturday] {
            XCTAssertTrue(grid.weeks.joined().contains(grid.monthDays.lowerBound))
            XCTAssertTrue(grid.weeks.joined().contains(grid.monthDays.upperBound))
        }
    }
}
