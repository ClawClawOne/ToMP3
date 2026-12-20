import XCTest
@testable import ToMP3

final class LameCheckTests: XCTestCase {
    func testLameLinked() {
        XCTAssertFalse(LameCheck.version.isEmpty)
        XCTAssertNotEqual(LameCheck.version, "unknown")
    }
}
