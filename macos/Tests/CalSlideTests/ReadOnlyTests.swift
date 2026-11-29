import XCTest

/// CalSlide is a viewer: nothing in the app may ever write to a calendar.
final class ReadOnlyTests: XCTestCase {
    func testSourcesNeverWriteToEventStore() throws {
        let sources = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("Sources")
        let files = FileManager.default.enumerator(at: sources, includingPropertiesForKeys: nil)!
            .compactMap { $0 as? URL }.filter { $0.pathExtension == "swift" }
        XCTAssertFalse(files.isEmpty)
        let writes = try NSRegularExpression(pattern: #"\.(save|remove|commit|saveCalendar|removeCalendar)\("#)
        for file in files {
            let text = try String(contentsOf: file, encoding: .utf8)
            for (n, line) in text.split(separator: "\n", omittingEmptySubsequences: false).enumerated() {
                let s = String(line)
                guard s.contains("store") || s.contains("EKEventStore") || s.contains("EKEvent") else { continue }
                let hit = writes.firstMatch(in: s, range: NSRange(s.startIndex..., in: s))
                XCTAssertNil(hit, "\(file.lastPathComponent):\(n + 1) writes to the event store: \(s)")
            }
        }
    }
}
