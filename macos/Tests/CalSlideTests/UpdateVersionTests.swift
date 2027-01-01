import Foundation
import UpdaterKit
import XCTest

/// An installed 0.x copy has to take 1.0.0 as an update, and never the other way round.
final class UpdateVersionTests: XCTestCase {
    private func check(_ tag: String, current: String) throws -> UpdateCheckResult {
        let json = """
        {"tag_name":"\(tag)","body":"- Note","published_at":null,
         "assets":[{"name":"CalSlide.dmg","browser_download_url":"https://example.com/CalSlide.dmg"}]}
        """
        return UpdateCheckResult.evaluate(try Release.decode(Data(json.utf8)), current: current, matcher: .dmg)
    }

    func testFullVersionIsNewerThanEveryZeroVersion() throws {
        for current in ["0.1.0", "0.4.1", "0.99.99"] {
            guard case .available(let version, _, _) = try check("v1.0.0", current: current) else {
                return XCTFail("1.0.0 isn't offered to \(current)")
            }
            XCTAssertEqual(version, "1.0.0")
        }
        XCTAssertEqual(try check("v1.0.0", current: "1.0.0"), .upToDate)
        XCTAssertEqual(try check("v0.4.1", current: "1.0.0"), .upToDate)
    }
}
