// App/SpanAutosave.swift — saves the visible span once it stops moving (0.5 s after the last change), so a
// pan or a pinch writes the defaults once, not on every frame. `flush()` saves a pending span at once (quit).
import CalSlideCore
import Foundation
import Observation

@MainActor
final class SpanAutosave {
    private let model: TimelineModel
    private let delay: Duration
    private let save: @MainActor (TimeSpan) -> Void
    private var pending: Task<Void, Never>?
    private var dirty = false

    init(model: TimelineModel, delay: Duration = .milliseconds(500), save: @escaping @MainActor (TimeSpan) -> Void) {
        self.model = model
        self.delay = delay
        self.save = save
        observe()
    }

    /// Saves now if the span changed since the last save.
    func flush() {
        pending?.cancel()
        pending = nil
        guard dirty else { return }
        dirty = false
        save(model.span)
    }

    private func observe() {
        withObservationTracking {
            _ = model.span
        } onChange: { [weak self] in
            // The model lives on the main actor, so its setter (and this) runs there.
            MainActor.assumeIsolated { self?.changed() }
        }
    }

    private func changed() {
        dirty = true
        pending?.cancel()
        let delay = delay
        pending = Task { [weak self] in
            try? await Task.sleep(for: delay)
            guard !Task.isCancelled else { return }
            self?.flush()
        }
        // Re-arm once the new value is in (onChange fires before the set).
        Task { [weak self] in self?.observe() }
    }
}
