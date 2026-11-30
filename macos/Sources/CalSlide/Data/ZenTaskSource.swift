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
                self?.scheduleReload(after: 0)
            }
        }
    }

    /// Synchronous read (snapshots, tests).
    func loadNow() {
        let (feed, exists) = Self.read(url)
        apply(feed: feed, exists: exists)
    }

    /// Reads and decodes off the main actor, then applies the result.
    func reload() async {
        let url = url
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

    private func scheduleReload(after seconds: Double) {
        reloadTask?.cancel()
        reloadTask = Task { [weak self] in
            if seconds > 0 { try? await Task.sleep(for: .seconds(seconds)) }
            guard !Task.isCancelled else { return }
            await self?.reload()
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
                self.scheduleReload(after: 0.2)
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
