import XCTest
@testable import ReticlePipeline

final class FileStemTests: XCTestCase {

    func testOnlyImageExtensionsAreDropped() {
        XCTAssertEqual(LocalFileOutput.fileStem(from: "2026-12-29_1.png"), "2026-12-29_1")
        XCTAssertEqual(LocalFileOutput.fileStem(from: "Safari 18.2"), "Safari 18.2")
    }

    func testNamesTheFileSystemWouldRefuse() {
        XCTAssertEqual(LocalFileOutput.fileStem(from: "a/b:c"), "a-b-c")
        XCTAssertEqual(LocalFileOutput.fileStem(from: "..hidden"), "hidden")
        XCTAssertEqual(LocalFileOutput.fileStem(from: ""), "screenshot")
        XCTAssertLessThanOrEqual(
            LocalFileOutput.fileStem(from: String(repeating: "가", count: 300)).utf8.count, 230)
    }

    func testPNGAndJPEGCanAlwaysBeWritten() {
        XCTAssertTrue(LocalFileOutput.canEncode("png"))
        XCTAssertTrue(LocalFileOutput.canEncode("jpeg"))
    }
}
