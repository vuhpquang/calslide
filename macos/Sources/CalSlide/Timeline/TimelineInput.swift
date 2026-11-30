// Timeline/TimelineInput.swift — NSEvents → TimelineModel (spec goal 4): vertical scroll (any device) and
// pinch zoom at the pointer; horizontal scroll or Shift+wheel pans; ←/→ page, T today, +/− zoom, Esc closes
// the details, then the open day. Hover drives the slide (Slide) or the hover card (Click). With time slots on,
// the hour-range handles show while the pointer is in the hour gutter: drag one to move that end of the range,
// double-click one to reset it to the whole day (spec goal 16). The model applies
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
        case 49, 36, 76: return .summary  // Space, Return, Enter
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
        updateHourGutter(at: p)
        updateCursor(at: p)
        startAnimatingIfNeeded()
    }

    /// Shows or hides the hour handles as the pointer enters or leaves the hour gutter (no fade).
    private func updateHourGutter(at p: CGPoint?) {
        let inside = p.map { prefs.timeSlots && renderer.hourArea?.gutterContains($0) == true } ?? false
        if inside != pointerInHourGutter {
            pointerInHourGutter = inside
            needsDisplay = true
        }
    }

    /// The handle under `p`, when the handles show.
    private func hourHandle(at p: CGPoint) -> HourHandle? {
        guard showsHourHandles else { return nil }
        return renderer.hourArea?.handle(at: p)
    }

    override func mouseEntered(with event: NSEvent) { mouseMoved(with: event) }

    override func mouseExited(with event: NSEvent) {
        pointer = nil
        model.hover(at: nil, size: bounds.size)
        if hourDrag == nil {
            updateHourGutter(at: nil)
            NSCursor.arrow.set()
        }
        startAnimatingIfNeeded()
    }

    override func mouseDown(with event: NSEvent) {
        lastMouseDown = event.timestamp
        window?.makeFirstResponder(self)
        let p = convert(event.locationInWindow, from: nil)
        mouseDownOnHandle = false
        selecting = false
        guard let handle = hourHandle(at: p), let area = renderer.hourArea else {
            if event.clickCount == 1 { _ = beginHeaderSelection(at: p) }
            return
        }
        mouseDownOnHandle = true
        if event.clickCount >= 2 {
            hourDrag = nil
            model.resetHourRange()
        } else {
            hourDrag = (handle, area)
        }
    }

    override func mouseDragged(with event: NSEvent) {
        if selecting {
            extendHeaderSelection(at: convert(event.locationInWindow, from: nil))
            return
        }
        guard let drag = hourDrag else { return }
        let p = convert(event.locationInWindow, from: nil)
        model.dragHourHandle(drag.handle, toY: Double(p.y - drag.area.top), height: Double(drag.area.bottom - drag.area.top))
        NSCursor.resizeUpDown.set()
    }

    override func mouseUp(with event: NSEvent) {
        let p = convert(event.locationInWindow, from: nil)
        if mouseDownOnHandle {
            // A handle drag or double-click: not a click on the day or an event.
            mouseDownOnHandle = false
            if hourDrag != nil {
                hourDrag = nil
                model.endHourDrag()
                needsDisplay = true
            }
            pointer = bounds.contains(p) ? p : nil
            updateHourGutter(at: pointer)
            if let pointer { updateCursor(at: pointer) } else { NSCursor.arrow.set() }
            return
        }
        if selecting, finishHeaderSelection() { return }
        guard bounds.contains(p) else { return }
        pointer = p
        // The transient details popover closes on this click's mouse-down; the click did only that,
        // unless it landed on another event (then it opens that one).
        if let dismissal = details.lastMouseDismissal, dismissal.window === window, dismissal.time >= lastMouseDown {
            details.lastMouseDismissal = nil
            guard model.hitRegions.contains(where: { $0.rect.contains(p) }) else { return }
        }
        // A double-click on a day (not on an event) opens its summary; in Click mode the first click already
        // opened the day, and the second must not close it again.
        if event.clickCount >= 2, !model.hitRegions.contains(where: { $0.rect.contains(p) }), let day = day(at: p) {
            model.showDaySummary(day: day)
            return
        }
        _ = model.click(x: Double(p.x), y: Double(p.y))
        startAnimatingIfNeeded()
    }

    private func updateCursor(at p: CGPoint) {
        let handle = hourHandle(at: p)
        var tip = handle.map {
            $0 == .start ? String(localized: "Drag to change the first hour") : String(localized: "Drag to change the last hour")
        }
        if tip == nil { tip = renderer.pillRegions.last(where: { $0.rect.contains(p) })?.label }
        if toolTip != tip { toolTip = tip }
        if handle != nil {
            NSCursor.resizeUpDown.set()
        } else if model.hitRegions.contains(where: { $0.rect.contains(p) }) {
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
}
