// Timeline/TimelineRepresentable.swift — hosts the AppKit canvas (timeline or tiles) and the year band in SwiftUI.
import AppKit
import SwiftUI

struct TimelineRepresentable: NSViewRepresentable {
    let model: TimelineModel
    let store: CalendarStore
    let prefs: Prefs

    func makeNSView(context: Context) -> TimelineCanvas {
        TimelineCanvas(model: model, store: store, prefs: prefs)
    }

    func updateNSView(_ nsView: TimelineCanvas, context: Context) {}
}

/// The overview band above the canvas, as in direction C (unless Settings → Appearance hides it): the
/// timeline, or the month tiles in Tiles view.
struct TimelineScreen: View {
    let env: AppEnvironment

    var body: some View {
        VStack(spacing: 0) {
            if env.prefs.showOverview {
                OverviewBandRepresentable(model: env.timeline, store: env.store)
                    .frame(height: Theme.Size.overview)
            }
            if env.prefs.view == .tiles {
                TilesRepresentable(model: env.timeline, store: env.store, prefs: env.prefs)
            } else {
                TimelineRepresentable(model: env.timeline, store: env.store, prefs: env.prefs)
            }
        }
    }
}
