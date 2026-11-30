import XCTest

/// CalSlide is a viewer: nothing in the app may ever write to a calendar.
///
/// Three rules, all case-insensitive:
/// 1. Only `Data/EventKitSource.swift` may `import EventKit` or name `EKEventStore`, so it is the only file
///    that can reach the event store at all.
/// 2. That file contains none of EventKit's write calls (or the write-only access request), anywhere —
///    whatever the variable is called (`ekStore`, `reader.value`, …).
/// 3. Belt and braces everywhere else: no line that mentions a store or an `EKEvent` calls `.save(`,
///    `.remove(`, `.commit(`, `.reset(`, `.saveCalendar(` or `.removeCalendar(`.
final class ReadOnlyTests: XCTestCase {
    static let eventKitFile = "EventKitSource.swift"
    static let eventKitOnly = ["import eventkit", "ekeventstore"]
    static let writeCalls = ["save(", "remove(", "commit(", "savecalendar", "removecalendar",
                             "requestwriteonlyaccess", "reset("]
    static let storeLineWrites = try! NSRegularExpression(
        pattern: #"\.(save|remove|commit|reset|saveCalendar|removeCalendar)\("#, options: [.caseInsensitive])

    /// Every rule broken by `files` (file name → contents), as readable messages.
    static func violations(in files: [(name: String, text: String)]) -> [String] {
        var found: [String] = []
        for (name, text) in files {
            let lower = text.lowercased()
            if name == eventKitFile {
                for call in writeCalls where lower.contains(call) {
                    found.append("\(name) contains '\(call)': EventKit writes are not allowed")
                }
            }
            for (n, line) in text.split(separator: "\n", omittingEmptySubsequences: false).enumerated() {
                let s = String(line), l = s.lowercased()
                if name != eventKitFile, let token = eventKitOnly.first(where: { l.contains($0) }) {
                    found.append("\(name):\(n + 1) uses '\(token)' outside \(eventKitFile): \(s)")
                }
                guard l.contains("store") || l.contains("ekevent") else { continue }
                if storeLineWrites.firstMatch(in: s, range: NSRange(s.startIndex..., in: s)) != nil {
                    found.append("\(name):\(n + 1) writes to a store: \(s)")
                }
            }
        }
        return found
    }

    func testSourcesNeverWriteToEventStore() throws {
        let sources = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("Sources")
        let urls = FileManager.default.enumerator(at: sources, includingPropertiesForKeys: nil)!
            .compactMap { $0 as? URL }.filter { $0.pathExtension == "swift" }
        let files = try urls.map { (name: $0.lastPathComponent, text: try String(contentsOf: $0, encoding: .utf8)) }
        XCTAssertTrue(files.contains { $0.name == Self.eventKitFile }, "the EventKit file moved: update this test")
        XCTAssertTrue(files.contains { $0.name == "CalendarStore.swift" })
        XCTAssertEqual(Self.violations(in: files), [])
    }

    /// The rules bite: each of these must be caught, whatever the variable is called.
    func testRulesCatchWrites() {
        let caught: [(String, String)] = [
            ("EventKitSource.swift", "reader.value.commit()"),
            ("EventKitSource.swift", "try ekStore.save(event, span: .thisEvent)"),
            ("EventKitSource.swift", "try reader.value.remove(event, span: .futureEvents, commit: true)"),
            ("EventKitSource.swift", "try ekStore.saveCalendar(cal, commit: true)"),
            ("EventKitSource.swift", "ekStore.requestWriteOnlyAccessToEvents { _, _ in }"),
            ("EventKitSource.swift", "ekStore.reset()"),
            ("CalendarStore.swift", "import EventKit"),
            ("MainView.swift", "let s = EKEventStore()"),
            ("CalendarStore.swift", "try ekStore.save(e, span: .thisEvent)"),
            ("TimelineModel.swift", "try theStore.Remove(x)"),
        ]
        for (name, line) in caught {
            XCTAssertFalse(Self.violations(in: [(name, line)]).isEmpty, "not caught: \(name): \(line)")
        }
    }

    /// Innocent code passes.
    func testRulesAllowReads() {
        let fine: [(String, String)] = [
            ("CalendarStore.swift", "prefs.hiddenCalendars.subtract([id])"),
            ("CalendarStore.swift", "self.loading.subtract(keys)"),
            ("EventKitSource.swift", "import EventKit"),
            ("EventKitSource.swift", "private var ekStore = EKEventStore()"),
            ("EventKitSource.swift", "NotificationCenter.default.removeObserver(self, name: .EKEventStoreChanged, object: old)"),
            ("EventKitSource.swift", "reader.value.events(matching: predicate.value)"),
            ("Defaults.swift", "CalSlideDefaults.store.removeObject(forKey: key)"),
        ]
        for (name, line) in fine {
            XCTAssertEqual(Self.violations(in: [(name, line)]), [], "\(name): \(line)")
        }
    }

    /// CalSlide never opens a network connection (app-shell's updater, in Vendor/, is the only exception).
    static let networkTokens = ["URLSession", "URLRequest", "NWConnection", "import Network", "NSURLConnection"]

    func testOwnSourcesNeverUseTheNetwork() throws {
        let root = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("Sources")
        let urls = FileManager.default.enumerator(at: root, includingPropertiesForKeys: nil)!
            .compactMap { $0 as? URL }.filter { $0.pathExtension == "swift" }
        XCTAssertGreaterThan(urls.count, 20)
        var found: [String] = []
        for url in urls {
            let text = try String(contentsOf: url, encoding: .utf8)
            for token in Self.networkTokens where text.contains(token) { found.append("\(url.lastPathComponent): \(token)") }
        }
        XCTAssertEqual(found, [])
    }
}
