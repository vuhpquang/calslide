// App/Bench.swift — `CALSLIDE_BENCH=1`: times the timeline's frame (snapshot build + draw) offscreen on
// fixture calendars, sweeping the slide's focus across a 31-day month in 120 steps, 3 times; then the Tiles
// frame, sweeping the open tile across the month grid row by row the same way; prints p50/p95 and quits.
// Run it on a release build: `swift build -c release && CALSLIDE_BENCH=1 .build/release/CalSlide`.
import AppKit
import CalSlideCore
import QuartzCore

@MainActor
enum Bench {
    static var isRequested: Bool { ProcessInfo.processInfo.environment["CALSLIDE_BENCH"] == "1" }

    static func run() async {
        let suite = "com.vuhpquang.calslide.bench"
        UserDefaults().removePersistentDomain(forName: suite)
        defer { UserDefaults().removePersistentDomain(forName: suite) }
        guard let defaults = UserDefaults(suiteName: suite) else { return }
        let env = FixtureEnvironment.make(defaults: defaults)
        let model = env.timeline
        let month = TimeSpan.month(containing: model.today, indexer: env.indexer)
        model.span = month
        // 50 highlights over the year (1–5 days each, the first few around the month), so the tint, the pills
        // and the band marks are part of every frame measured below.
        let today = model.today
        for i in 0..<50 {
            let start = today - 20 + i * 7 + (i % 3)
            let color = HighlightColor.allCases[i % HighlightColor.allCases.count]
            env.prefs.addHighlight(Highlight(label: i % 4 == 3 ? "" : "Highlight \(i)", color: color,
                                             start: CalendarDate(day: start, indexer: env.indexer),
                                             end: CalendarDate(day: start + i % 5, indexer: env.indexer)))
        }
        await env.store.waitForLoads()

        let size = CGSize(width: Snapshot.contentSize.width, height: Snapshot.contentSize.height - Theme.Size.overview)
        let scale = 2
        guard let ctx = CGContext(data: nil, width: Int(size.width) * scale, height: Int(size.height) * scale,
                                  bitsPerComponent: 8, bytesPerRow: 0,
                                  space: CGColorSpace(name: CGColorSpace.sRGB) ?? CGColorSpaceCreateDeviceRGB(),
                                  bitmapInfo: CGImageAlphaInfo.premultipliedFirst.rawValue
                                      | CGBitmapInfo.byteOrder32Little.rawValue) else { return }
        ctx.translateBy(x: 0, y: size.height * CGFloat(scale))
        ctx.scaleBy(x: CGFloat(scale), y: -CGFloat(scale))

        let year = TimeSpan(start: Double(today - 120), dayCount: 366)
        for (view, wide) in [(ViewMode.timeline, false), (.tiles, false), (.timeline, true)] {
            model.setView(view)
            model.span = wide ? year : month
            await env.store.waitForLoads()
            let canvas = view == .tiles
                ? TilesCanvas(model: model, store: env.store, prefs: env.prefs)
                : TimelineCanvas(model: model, store: env.store, prefs: env.prefs)
            canvas.frame = CGRect(origin: .zero, size: size)
            canvas.appearance = NSAppearance(named: .aqua)
            let rows = Double(model.monthGrid.weeks.count)
            for (name, slots) in [("stacked", false), ("time slots", true)] {
                env.prefs.timeSlots = slots
                var times: [Double] = []
                var builds: [Double] = []
                for _ in 0..<3 {
                    for step in 0..<120 {
                        let f = (Double(step) + 0.5) / 120
                        if view == .tiles {
                            // Row by row through the grid: the open tile glides along each week.
                            let along = f * rows * 7
                            model.pose(focus: along.truncatingRemainder(dividingBy: 7), row: (along / 7).rounded(.down) + 0.5,
                                       progress: 1)
                        } else {
                            let range = wide ? year : month
                            model.pose(focus: range.start + f * range.dayCount, progress: 1)
                        }
                        let t0 = CACurrentMediaTime()
                        canvas.render(in: ctx)
                        times.append((CACurrentMediaTime() - t0) * 1000)
                        let t1 = CACurrentMediaTime()
                        if view == .tiles {
                            _ = canvas.data.tilesFrame(size: size, text: canvas.renderer.text)
                        } else {
                            _ = canvas.data.frame(size: size, text: canvas.renderer.text)
                        }
                        builds.append((CACurrentMediaTime() - t1) * 1000)
                    }
                }
                times.sort()
                builds.sort()
                print(String(format: "bench %@ %@: %d frames, p50 %.2f ms, p95 %.2f ms, max %.2f ms (frame build p50 %.2f ms)",
                             wide ? "year" : view.rawValue, name, times.count, percentile(times, 0.5), percentile(times, 0.95),
                             times.last ?? 0, percentile(builds, 0.5)))
            }
        }
    }

    private static func percentile(_ sorted: [Double], _ p: Double) -> Double {
        sorted.isEmpty ? 0 : sorted[min(Int(Double(sorted.count) * p), sorted.count - 1)]
    }
}
