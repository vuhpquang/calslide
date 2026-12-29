import AppKit
import CalSlideCore
import XCTest
@testable import CalSlide

/// What a drawn frame says back: the hour gutter's area and hit regions, and the open day's background.
@MainActor
final class TimelineDrawingTests: XCTestCase {
    private var suiteName = ""
    private var defaults: UserDefaults!
    private var env: AppEnvironment!

    override func setUp() async throws {
        suiteName = "calslide.tests.drawing.\(UUID().uuidString)"
        defaults = UserDefaults(suiteName: suiteName)
        env = FixtureEnvironment.make(defaults: defaults)
        env.timeline.span = TimeSpan.month(containing: env.timeline.today, indexer: env.indexer)
        await env.store.waitForLoads()
    }

    override func tearDown() async throws {
        defaults.removePersistentDomain(forName: suiteName)
        defaults = nil
        env = nil
    }

    private let size = CGSize(width: 1180, height: 622)

    private func draw() throws -> (canvas: TimelineCanvas, hits: [HitRegion], pixels: NSBitmapImageRep) {
        let canvas = TimelineCanvas(model: env.timeline, store: env.store, prefs: env.prefs)
        canvas.appearance = NSAppearance(named: .aqua)
        canvas.frame = CGRect(origin: .zero, size: size)
        let rep = try XCTUnwrap(NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(size.width), pixelsHigh: Int(size.height),
                                                 bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                                                 colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0))
        let ctx = try XCTUnwrap(NSGraphicsContext(bitmapImageRep: rep)).cgContext
        ctx.translateBy(x: 0, y: size.height)
        ctx.scaleBy(x: 1, y: -1)
        canvas.render(in: ctx)
        return (canvas, env.timeline.hitRegions, rep)
    }

    func testNoEventReachesIntoTheGutter() throws {
        env.prefs.timeSlots = true
        // Half of the first day is cut off: its events would start under the gutter.
        env.timeline.span = env.timeline.span.panned(byDays: 0.5)
        let (canvas, hits, _) = try draw()
        XCTAssertFalse(hits.isEmpty)
        XCTAssertTrue(hits.allSatisfy { $0.rect.minX >= Theme.Size.hourGutter }, "a click in the gutter hit an event")
        let area = try XCTUnwrap(canvas.renderer.hourArea)
        for which in [HourHandle.start, .end] {
            let handle = area.handleRect(which)
            XCTAssertGreaterThanOrEqual(handle.minX, 0)
            XCTAssertLessThanOrEqual(handle.maxX, Theme.Size.hourGutter, "the handles stay in their column")
        }
    }

    func testEveryHourFitsTheGutterInBothClocks() {
        env.prefs.timeSlots = true
        let text = TextCache()
        for format in [TimeFormat.h12, .h24] {
            env.prefs.timeFormat = format
            let labels = TimelineData(model: env.timeline, store: env.store, prefs: env.prefs)
                .frame(size: size, text: text).hourLabels
            XCTAssertEqual(labels.count, 24)
            for label in labels.values {
                XCTAssertLessThanOrEqual(text.width(label, .smallStrong), Theme.Size.hourGutter - Theme.Slots.labelInset, label)
            }
        }
    }

    /// The colour in the open or closed column of `today`, near the bottom (below its events).
    private func backgroundOfToday(open: Bool) throws -> NSColor {
        let model = env.timeline
        model.pose(focus: open ? Double(model.today) + 0.5 : nil, progress: open ? 1 : 0)
        let column = try XCTUnwrap(model.columns(width: Double(size.width)).first { $0.day == model.today })
        let (_, _, pixels) = try draw()
        return try XCTUnwrap(pixels.colorAt(x: Int(column.x + column.width / 2), y: Int(size.height) - 30))
    }

    func testTodayKeepsItsBackgroundWhenItOpens() throws {
        let closed = try backgroundOfToday(open: false), open = try backgroundOfToday(open: true)
        XCTAssertNotEqual(closed, NSColor(deviceRed: 1, green: 1, blue: 1, alpha: 1))
        XCTAssertEqual(open.greenComponent, closed.greenComponent, accuracy: 0.01)
        XCTAssertEqual(open.redComponent, closed.redComponent, accuracy: 0.01)
        env.prefs.todayBackground = false
        let plain = try backgroundOfToday(open: true)
        XCTAssertGreaterThan(plain.redComponent, open.redComponent, "off: the plain card")
    }

    func testAHighlightedDayKeepsItsTintWhenItOpens() throws {
        let date = CalendarDate(day: env.timeline.today, indexer: env.indexer)
        env.prefs.addHighlight(Highlight(label: "", color: .red, start: date, end: date))
        let closed = try backgroundOfToday(open: false), open = try backgroundOfToday(open: true)
        XCTAssertEqual(open.greenComponent, closed.greenComponent, accuracy: 0.01)
        XCTAssertEqual(open.redComponent, closed.redComponent, accuracy: 0.01)
        XCTAssertGreaterThan(open.redComponent, open.greenComponent)
    }
}
