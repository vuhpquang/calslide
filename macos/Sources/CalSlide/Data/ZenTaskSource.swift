// Data/ZenTaskSource.swift — reads ZenTask's local calendar feed (one JSON file, written by ZenTask's Mac
// app) and tells its owner when it changes. Read-only and offline: it never opens a connection and never
// touches ZenTask's database. A missing, half-written, garbage or unknown-version file is "no ZenTask data".
import AppKit
import CalSlideCore
import Foundation
import Observation

@MainActor
@Observable
final class ZenTaskSource {
    /// The decoded feed; nil when there is no usable file.
    private(set) var feed: ZenTaskFeed?
    /// The file is there (even if unusable); Settings → Calendars shows its ZenTask section only then.
    private(set) var fileExists = false

    @ObservationIgnored let url: URL
    @ObservationIgnored var onChange: (@MainActor () -> Void)?
    /// How often a missing folder is looked for again (also on every activation).
    @ObservationIgnored private let retryInterval: Duration
    @ObservationIgnored private var watcher: DispatchSourceFileSystemObject?
    @ObservationIgnored private var activation: NSObjectProtocol?
    @ObservationIgnored private var reloadTask: Task<Void, Never>?
    /// Modification date and size of the feed file as last read: the folder holds other files (`widget.json` …)
    /// that change all the time, and only this file's change is worth a reload.
    @ObservationIgnored private var lastSignature: FileSignature?

    struct FileSignature: Equatable {
        let modified: Date
        let size: Int
    }
    @ObservationIgnored private var retryTask: Task<Void, Never>?

    init(url: URL, retryInterval: Duration = .seconds(30)) {
        self.url = url
        self.retryInterval = retryInterval
    }

    /// The feed's location: ZenTask's release folder; in DEBUG, `CALSLIDE_ZENTASK_FEED` overrides it.
    static func defaultURL() -> URL { overrideURL() ?? ZenTaskFeed.defaultURL(dev: false) }

    /// DEBUG only: `CALSLIDE_ZENTASK_FEED=<path>` points the source at a hand-written file.
    static func overrideURL() -> URL? {
        #if DEBUG
        if let path = ProcessInfo.processInfo.environment["CALSLIDE_ZENTASK_FEED"], !path.isEmpty {
            return URL(fileURLWithPath: path)
        }
        #endif
        return nil
    }

    /// Reads the file (off the main actor), then keeps it fresh: a watch on its folder (ZenTask replaces the
    /// file by a rename, so the file's own inode is no use; the watch is re-armed when the folder itself is
    /// deleted or renamed, and retried while it is missing) and a recheck whenever CalSlide becomes active.
    func start() {
        scheduleReload(after: 0)
        watchFolder()
        activation = NotificationCenter.default.addObserver(
            forName: NSApplication.didBecomeActiveNotification, object: nil, queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated {
                self?.watchFolder()
                self?.scheduleReload(after: 0, onlyIfChanged: true)
            }
        }
    }

    /// The feed file's modification date and size; nil when it isn't there.
    nonisolated static func signature(of url: URL) -> FileSignature? {
        guard let a = try? FileManager.default.attributesOfItem(atPath: url.path),
              let date = a[.modificationDate] as? Date, let size = a[.size] as? Int else { return nil }
        return FileSignature(modified: date, size: size)
    }

    /// Reloads when the feed file's modification date or size differs from the last read (a folder event for
    /// some other file does nothing). Returns whether it reloaded.
    @discardableResult
    func reloadIfChanged() async -> Bool {
        let now = Self.signature(of: url)
        guard now != lastSignature else { return false }
        await reload()
        return true
    }

    /// Synchronous read (snapshots, tests).
    func loadNow() {
        lastSignature = Self.signature(of: url)
        let (feed, exists) = Self.read(url)
        apply(feed: feed, exists: exists)
    }

    /// Reads and decodes off the main actor, then applies the result.
    func reload() async {
        let url = url
        lastSignature = Self.signature(of: url)
        let (feed, exists) = await Task.detached(priority: .utility) { Self.read(url) }.value
        apply(feed: feed, exists: exists)
    }

    private nonisolated static func read(_ url: URL) -> (ZenTaskFeed?, Bool) {
        let data = try? Data(contentsOf: url)
        return (data.flatMap(ZenTaskFeed.decode), FileManager.default.fileExists(atPath: url.path))
    }

    private func apply(feed new: ZenTaskFeed?, exists: Bool) {
        if exists != fileExists { fileExists = exists }
        guard new != feed else { return }
        feed = new
        onChange?()
    }

    /// `onlyIfChanged`: folder events and activations skip the read when the file is as it was.
    private func scheduleReload(after seconds: Double, onlyIfChanged: Bool = false) {
        reloadTask?.cancel()
        reloadTask = Task { [weak self] in
            if seconds > 0 { try? await Task.sleep(for: .seconds(seconds)) }
            guard !Task.isCancelled else { return }
            if onlyIfChanged { await self?.reloadIfChanged() } else { await self?.reload() }
        }
    }

    /// Watches the feed's folder; if it can't be opened (no ZenTask folder yet, or it was just removed), tries
    /// again every `retryInterval` until it can.
    private func watchFolder() {
        guard watcher == nil else { return }
        let fd = open(url.deletingLastPathComponent().path, O_EVTONLY)
        guard fd >= 0 else {
            startRetrying()
            return
        }
        let source = DispatchSource.makeFileSystemObjectSource(fileDescriptor: fd, eventMask: [.write, .rename, .delete],
                                                               queue: .main)
        source.setEventHandler { [weak self, weak source] in
            let events = source?.data ?? []
            MainActor.assumeIsolated {
                guard let self else { return }
                if events.contains(.delete) || events.contains(.rename) {
                    // The watched folder itself is gone (or moved): this fd points at a dead inode.
                    self.watcher?.cancel()
                    self.watcher = nil
                    self.watchFolder()
                }
                self.scheduleReload(after: 0.2, onlyIfChanged: true)
            }
        }
        source.setCancelHandler { close(fd) }
        source.resume()
        watcher = source
    }

    private func startRetrying() {
        guard retryTask == nil else { return }
        retryTask = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: self?.retryInterval ?? .seconds(30))
                guard let self else { return }
                self.watchFolder()
                if self.watcher != nil {
                    self.retryTask = nil
                    await self.reload()
                    return
                }
            }
        }
    }
}
