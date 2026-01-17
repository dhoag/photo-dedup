import XCTest
@testable import PhotoDedupCore

final class PhotoDedupCoreTests: XCTestCase {
    func testVersion() {
        XCTAssertEqual(PhotoDedupCore.version, "0.1.0")
    }
}
