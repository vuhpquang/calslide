import CalSlideCore
import XCTest

final class SmokeTests: XCTestCase {
    func testCoreLinks() {
        XCTAssertEqual(CalSlideCore.version, 1)
    }
}
