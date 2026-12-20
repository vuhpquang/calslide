// Timeline/TimelineHighlights.swift — the canvas's side of custom highlighted days: the right-click menu,
// the drag across day headers (Timeline) / date labels (Tiles) that selects a range, and the editor popover.
import AppKit
import CalSlideCore
import os

extension TimelineCanvas {
    // MARK: Where a point is

    /// The day under `p` in either view (nil outside the days).
    func day(at p: CGPoint) -> Int? {
        if model.isTiles {
            let inGrid = CGPoint(x: p.x, y: max(p.y, Theme.Tiles.weekdayHeader))
            return p.y >= Theme.Tiles.weekdayHeader ? model.tile(at: inGrid)?.day : nil
        }
        return model.day(at: Double(p.x), width: Double(bounds.width))
    }

    /// The day whose header (Timeline) or date line (Tiles) `p` is on: where a selection drag starts.
    func headerDay(at p: CGPoint) -> Int? {
        if model.isTiles {
            guard let tile = model.tile(at: p), p.y - tile.rect.minY < Theme.Tiles.dateLine else { return nil }
            return tile.day
        }
        guard p.y < Theme.Size.header else { return nil }
        return day(at: p)
    }

    /// Where the editor points for `days`: their header strip, or their first tile.
    func anchorRect(for days: ClosedRange<Int>) -> CGRect {
        if model.isTiles {
            let tile = model.tiles(size: bounds.size).first { days.contains($0.day) }
            return tile?.rect ?? fallbackAnchor
        }
        let columns = model.columns(width: Double(bounds.width)).filter { days.contains($0.day) }
        guard let first = columns.first, let last = columns.last else { return fallbackAnchor }
        return CGRect(x: first.x, y: 0, width: last.x + last.width - first.x, height: Theme.Size.header)
    }

    private var fallbackAnchor: CGRect {
        CGRect(origin: pointer ?? CGPoint(x: bounds.midX, y: bounds.midY),
               size: CGSize(width: Theme.Size.gridLine, height: Theme.Size.gridLine))
    }

    // MARK: Selection drag

    func beginHeaderSelection(at p: CGPoint) -> Bool {
        guard let day = headerDay(at: p) else { return false }
        model.beginSelection(day: day)
        selecting = true
        return true
    }

    func extendHeaderSelection(at p: CGPoint) {
        let day = model.isTiles ? model.tile(at: p)?.day : self.day(at: CGPoint(x: p.x, y: 0))
        if let day { model.extendSelection(to: day) }
    }

    /// The drag ended. Several days open the highlight editor; a one-day "drag" is a click on the date and
    /// opens that day's summary. Always true: the gesture is handled.
    func finishHeaderSelection() -> Bool {
        selecting = false
        let range = model.endSelection()
        if let range, range.count == 1 {
            model.clearSelection()
            model.showDaySummary(day: range.lowerBound)
            return true
        }
        if let range, range.count > 1 {
            openEditor(for: Highlight(label: "", color: .blue, start: CalendarDate(day: range.lowerBound, indexer: model.indexer),
                                      end: CalendarDate(day: range.upperBound, indexer: model.indexer)),
                       isNew: true, selecting: range)
            return true
        }
        model.clearSelection()
        return true
    }

    // MARK: Editor

    /// Opens the editor over `highlight`; `selecting` is shown in the accent while it is open.
    func openEditor(for highlight: Highlight, isNew: Bool, selecting range: ClosedRange<Int>) {
        guard window != nil else { return }
        Usage.opened(.highlightEditor)
        model.closeCards()
        model.setSelection(range)
        let prefs = self.prefs
        highlightEditor.show(highlight, isNew: isNew, indexer: model.indexer, relativeTo: anchorRect(for: range), of: self,
                             onSave: { saved in
                                 if isNew { prefs.addHighlight(saved) } else { prefs.updateHighlight(saved) }
                             },
                             onClose: { [weak self] in
                                 // Only the selection this editor showed: a drag begun since is someone else's.
                                 if self?.model.selection == range { self?.model.clearSelection() }
                             })
    }

    /// View → Highlight Day…: the editor for the open or hovered day (today without either).
    @objc func highlightDay(_ sender: Any?) {
        let day = model.targetDay ?? model.today
        let date = CalendarDate(day: day, indexer: model.indexer)
        openEditor(for: Highlight(label: "", color: .blue, start: date, end: date), isNew: true, selecting: day...day)
    }

    // MARK: Context menu

    override func menu(for event: NSEvent) -> NSMenu? {
        let p = convert(event.locationInWindow, from: nil)
        guard let day = day(at: p) else { return nil }
        let menu = NSMenu()
        menu.autoenablesItems = false
        menu.addItem(item(String(localized: "Show Day Summary"), #selector(showSummary(_:)), day))
        menu.addItem(.separator())
        menu.addItem(item(String(localized: "Highlight…"), #selector(newHighlight(_:)), day))
        let covering = data.highlights(on: day)
        for h in covering {
            let named = covering.count > 1 && !h.label.isEmpty
            menu.addItem(item(named ? String(localized: "Edit Highlight “\(h.label)”…") : String(localized: "Edit Highlight…"),
                              #selector(editHighlight(_:)), h.id))
            menu.addItem(item(named ? String(localized: "Remove Highlight “\(h.label)”") : String(localized: "Remove Highlight"),
                              #selector(removeHighlight(_:)), h.id))
        }
        return menu
    }

    private func item(_ title: String, _ action: Selector, _ object: Any) -> NSMenuItem {
        let item = NSMenuItem(title: title, action: action, keyEquivalent: "")
        item.target = self
        item.representedObject = object
        return item
    }

    @objc private func showSummary(_ sender: NSMenuItem) {
        if let day = sender.representedObject as? Int { model.showDaySummary(day: day) }
    }

    @objc private func newHighlight(_ sender: NSMenuItem) {
        guard let day = sender.representedObject as? Int else { return }
        let date = CalendarDate(day: day, indexer: model.indexer)
        openEditor(for: Highlight(label: "", color: .blue, start: date, end: date), isNew: true, selecting: day...day)
    }

    @objc private func editHighlight(_ sender: NSMenuItem) {
        guard let id = sender.representedObject as? UUID, let h = prefs.highlights.first(where: { $0.id == id }) else { return }
        openEditor(for: h, isNew: false, selecting: h.dayRange(indexer: model.indexer))
    }

    @objc private func removeHighlight(_ sender: NSMenuItem) {
        if let id = sender.representedObject as? UUID { prefs.removeHighlight(id: id) }
    }
}
