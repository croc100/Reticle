import CoreGraphics
import ReticleCore
import ReticleNaming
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

    func testSlashesInThePatternMakeSubfolders() async throws {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("reticle-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: directory) }
        let cgContext = try XCTUnwrap(CGContext(
            data: nil, width: 8, height: 4, bitsPerComponent: 8, bytesPerRow: 0,
            space: CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
        let shot = Screenshot(image: try XCTUnwrap(cgContext.makeImage()),
                              sourceRect: .zero, scaleFactor: 1)
        let output = LocalFileOutput(
            directory: directory,
            nameParser: NameParser(pattern: "../work/%width%x%height%_%counter%", counter: { 7 }))
        var context = CaptureContext(workflowID: UUID())
        try await output.execute(screenshot: shot, context: &context)

        let url = try XCTUnwrap(context.outputURLs.first)
        XCTAssertEqual(url.lastPathComponent, "8x4_7.png")
        XCTAssertEqual(url.deletingLastPathComponent().lastPathComponent, "work")
        XCTAssertTrue(url.path.hasPrefix(directory.path))
        XCTAssertTrue(FileManager.default.fileExists(atPath: url.path))
    }

    func testPNGAndJPEGCanAlwaysBeWritten() {
        XCTAssertTrue(LocalFileOutput.canEncode("png"))
        XCTAssertTrue(LocalFileOutput.canEncode("jpeg"))
    }
}
