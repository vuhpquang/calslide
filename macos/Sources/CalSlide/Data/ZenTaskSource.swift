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
    @ObservationIgnored private var watcher: DispatchSourceFileSystemObject?
    @ObservationIgnored private var activation: NSObjectProtocol?
    @ObservationIgnored private var reloadTask: Task<Void, Never>?

    init(url: URL) { self.url = url }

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

    /// Reads the file now, then keeps it fresh: a watch on its folder (ZenTask replaces the file by a rename,
    /// so the file's own inode is no use) and a recheck whenever CalSlide becomes active.
    func start() {
        loadNow()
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

    /// Synchronous read (start-up, snapshots, tests).
    func loadNow() {
        let data = try? Data(contentsOf: url)
        apply(data: data, exists: FileManager.default.fileExists(atPath: url.path))
    }

    /// Reads off the main actor, then applies the result.
    func reload() async {
        let url = url
        let (data, exists) = await Task.detached(priority: .utility) {
            (try? Data(contentsOf: url), FileManager.default.fileExists(atPath: url.path))
        }.value
        apply(data: data, exists: exists)
    }

    private func apply(data: Data?, exists: Bool) {
        let new = data.flatMap(ZenTaskFeed.decode)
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

    private func watchFolder() {
        guard watcher == nil else { return }
        let fd = open(url.deletingLastPathComponent().path, O_EVTONLY)
        guard fd >= 0 else { return }  // no ZenTask folder yet: the activation recheck tries again
        let source = DispatchSource.makeFileSystemObjectSource(fileDescriptor: fd, eventMask: [.write, .rename, .delete],
                                                               queue: .main)
        source.setEventHandler { [weak self] in
            MainActor.assumeIsolated { self?.scheduleReload(after: 0.2) }
        }
        source.setCancelHandler { close(fd) }
        source.resume()
        watcher = source
    }
}
