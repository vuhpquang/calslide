// Timeline/TimelineInput.swift — NSEvents → TimelineModel (spec goal 4): vertical scroll (any device) and
// pinch zoom at the pointer; horizontal scroll or Shift+wheel pans; ←/→ page, T today, +/− zoom, Esc closes
// the details, then the open day. Hover drives the slide (Slide) or the hover card (Click). The model applies
// Tiles' rules (←/→ and a sideways swipe turn the month, no zoom), so `TilesCanvas` shares all of this.
import AppKit
import CalSlideCore

/// The axis a trackpad scroll gesture locked onto when it began.
enum ScrollAxis {
    case pan, zoom
}

extension TimelineKey {
    /// The key a key-down means on the canvas, nil for keys it leaves alone (⌘-shortcuts go to menus).
    static func from(_ event: NSEvent) -> TimelineKey? {
        let mods = event.modifierFlags.intersection(.deviceIndependentFlagsMask).subtracting([.shift, .numericPad, .function])
        guard mods.isEmpty else { return nil }
        switch event.keyCode {
        case 123: return .left
        case 124: return .right
        case 53: return .escape
        default: break
        }
        switch event.charactersIgnoringModifiers {
        case "t", "T": return .today
        case "+", "=": return .zoomIn
        case "-", "_": return .zoomOut
        default: return nil
        }
    }
}

extension TimelineCanvas {
    // MARK: Pointer

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        for area in trackingAreas where area.owner === self { removeTrackingArea(area) }
        addTrackingArea(NSTrackingArea(rect: .zero, options: [.mouseMoved, .mouseEnteredAndExited,
                                                              .activeInActiveApp, .inVisibleRect],
                                       owner: self, userInfo: nil))
    }

    override func mouseMoved(with event: NSEvent) {
        let p = convert(event.locationInWindow, from: nil)
        pointer = p
        model.hover(at: p, size: bounds.size)
        updateCursor(at: p)
        startAnimatingIfNeeded()
    }

    override func mouseEntered(with event: NSEvent) { mouseMoved(with: event) }

    override func mouseExited(with event: NSEvent) {
        pointer = nil
        model.hover(at: nil, size: bounds.size)
        NSCursor.arrow.set()
        startAnimatingIfNeeded()
    }

    override func mouseDown(with event: NSEvent) {
        lastMouseDown = event.timestamp
        window?.makeFirstResponder(self)
    }

    override func mouseUp(with event: NSEvent) {
        let p = convert(event.locationInWindow, from: nil)
        guard bounds.contains(p) else { return }
        pointer = p
        // The transient details popover closes on this click's mouse-down; the click did only that,
        // unless it landed on another event (then it opens that one).
        if let dismissal = details.lastMouseDismissal, dismissal.window === window, dismissal.time >= lastMouseDown {
            details.lastMouseDismissal = nil
            guard model.hitRegions.contains(where: { $0.rect.contains(p) }) else { return }
        }
        _ = model.click(x: Double(p.x), y: Double(p.y))
        startAnimatingIfNeeded()
    }

    private func updateCursor(at p: CGPoint) {
        if model.hitRegions.contains(where: { $0.rect.contains(p) }) {
            NSCursor.pointingHand.set()
        } else {
            NSCursor.arrow.set()
        }
    }

    /// After a pan, a zoom or closing the details the pointer may sit over a different day, or have left the
    /// canvas: follow it.
    func refreshHover() {
        model.hover(at: pointer, size: bounds.size)
        startAnimatingIfNeeded()
    }

    // MARK: Scroll and pinch

    override func scrollWheel(with event: NSEvent) {
        let p = convert(event.locationInWindow, from: nil)
        // AppKit reports how the content should move; the model takes page deltas (positive = later / out).
        var dx = -Double(event.scrollingDeltaX)
        var dy = -Double(event.scrollingDeltaY)
        let precise = event.hasPreciseScrollingDeltas
        if precise {
            // A gesture locks onto its first axis and keeps it through its momentum; the next gesture (a
            // trackpad's `.began`/`.mayBegin`, or a phaseless device's next flick after a pause) starts over.
            let began = event.phase.contains(.began) || event.phase.contains(.mayBegin)
            let phaseless = event.phase.isEmpty && event.momentumPhase.isEmpty
            if model.scrollGestureEvent(began: began, phaseless: phaseless, at: event.timestamp) { scrollAxis = nil }
            if scrollAxis == nil, dx != 0 || dy != 0 { scrollAxis = abs(dx) > abs(dy) ? .pan : .zoom }
            switch scrollAxis {
            case .pan: dy = 0
            case .zoom: dx = 0
            case nil: break
            }
        }
        guard dx != 0 || dy != 0 else { return }
        model.scroll(dx: dx, dy: dy, at: Double(p.x), width: Double(bounds.width), precise: precise,
                     shift: event.modifierFlags.contains(.shift))
        refreshHover()
    }

    override func magnify(with event: NSEvent) {
        let p = convert(event.locationInWindow, from: nil)
        model.magnify(Double(event.magnification), at: Double(p.x), width: Double(bounds.width))
        refreshHover()
    }

    // MARK: Keys

    override func keyDown(with event: NSEvent) {
        guard let key = TimelineKey.from(event) else {
            super.keyDown(with: event)
            return
        }
        model.key(key)
        if key != .escape { refreshHover() }
    }

    override func cancelOperation(_ sender: Any?) {
        model.key(.escape)
    }
}
