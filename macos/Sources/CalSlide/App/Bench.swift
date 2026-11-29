// App/Bench.swift — `CALSLIDE_BENCH=1`: times the timeline's frame (snapshot build + draw) offscreen on
// fixture calendars, sweeping the slide's focus across a 31-day month in 120 steps, 3 times, then prints
// p50/p95 and quits. Run it on a release build: `swift build -c release && CALSLIDE_BENCH=1 .build/release/CalSlide`.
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
        await env.store.waitForLoads()

        let size = CGSize(width: Snapshot.contentSize.width, height: Snapshot.contentSize.height - Theme.Size.overview)
        let canvas = TimelineCanvas(model: model, store: env.store, prefs: env.prefs)
        canvas.frame = CGRect(origin: .zero, size: size)
        canvas.appearance = NSAppearance(named: .aqua)
        let scale = 2
        guard let ctx = CGContext(data: nil, width: Int(size.width) * scale, height: Int(size.height) * scale,
                                  bitsPerComponent: 8, bytesPerRow: 0,
                                  space: CGColorSpace(name: CGColorSpace.sRGB) ?? CGColorSpaceCreateDeviceRGB(),
                                  bitmapInfo: CGImageAlphaInfo.premultipliedFirst.rawValue
                                      | CGBitmapInfo.byteOrder32Little.rawValue) else { return }
        ctx.translateBy(x: 0, y: size.height * CGFloat(scale))
        ctx.scaleBy(x: CGFloat(scale), y: -CGFloat(scale))

        for (name, slots) in [("stacked", false), ("time slots", true)] {
            env.prefs.timeSlots = slots
            var times: [Double] = []
            var builds: [Double] = []
            for _ in 0..<3 {
                for step in 0..<120 {
                    let focus = month.start + (Double(step) + 0.5) / 120 * month.dayCount
                    model.pose(focus: focus, progress: 1)
                    let t0 = CACurrentMediaTime()
                    canvas.render(in: ctx)
                    times.append((CACurrentMediaTime() - t0) * 1000)
                    let t1 = CACurrentMediaTime()
                    _ = canvas.data.frame(size: size, text: canvas.renderer.text)
                    builds.append((CACurrentMediaTime() - t1) * 1000)
                }
            }
            times.sort()
            builds.sort()
            print(String(format: "bench %@: %d frames, p50 %.2f ms, p95 %.2f ms, max %.2f ms (frame build p50 %.2f ms)",
                         name, times.count, percentile(times, 0.5), percentile(times, 0.95), times.last ?? 0,
                         percentile(builds, 0.5)))
        }
    }

    private static func percentile(_ sorted: [Double], _ p: Double) -> Double {
        sorted.isEmpty ? 0 : sorted[min(Int(Double(sorted.count) * p), sorted.count - 1)]
    }
}
