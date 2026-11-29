// Tiles/TilesCanvas.swift — the Tiles view (spec goal 5): one month as weeks × 7. It is the timeline canvas
// drawing the month grid: the same input (the model applies Tiles' rules), slide spring and display link,
// hover card, details popover, palette and text caches. Only the frame and where the hover card points differ.
import AppKit
import CalSlideCore
import SwiftUI

@MainActor
final class TilesCanvas: TimelineCanvas {
    override init(model: TimelineModel, store: CalendarStore, prefs: Prefs) {
        super.init(model: model, store: store, prefs: prefs)
        setAccessibilityLabel(String(localized: "Month"))
    }

    override func render(in ctx: CGContext) {
        var frame = data.tilesFrame(size: bounds.size, text: renderer.text)
        frame.showHourHandles = showsHourHandles
        model.hitRegions = renderer.drawTiles(frame, palette: palette, in: ctx)
    }

    /// The hover card points at the hovered tile.
    override func hoverAnchor(_ day: Int) -> CGRect {
        model.tiles(size: bounds.size).first { $0.day == day }?.rect
            ?? CGRect(origin: pointer ?? CGPoint(x: bounds.midX, y: bounds.midY),
                      size: CGSize(width: Theme.Size.gridLine, height: Theme.Size.gridLine))
    }
}

struct TilesRepresentable: NSViewRepresentable {
    let model: TimelineModel
    let store: CalendarStore
    let prefs: Prefs

    func makeNSView(context: Context) -> TilesCanvas {
        TilesCanvas(model: model, store: store, prefs: prefs)
    }

    func updateNSView(_ nsView: TilesCanvas, context: Context) {}
}
