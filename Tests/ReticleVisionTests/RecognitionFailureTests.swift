import CoreGraphics
@testable import ReticleVision
import XCTest

/// Vision refuses images only a pixel or two wide, which is the easiest way to
/// make a request fail. A failure has to come back as an error, not a crash.
final class RecognitionFailureTests: XCTestCase {

    private func pixel() throws -> CGImage {
        let context = try XCTUnwrap(CGContext(
            data: nil, width: 1, height: 1, bitsPerComponent: 8, bytesPerRow: 0,
            space: CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
        return try XCTUnwrap(context.makeImage())
    }

    func testTextRecognitionReturnsOnTinyImage() async throws {
        let image = try pixel()
        _ = try? await OCRProcessor().recognizeText(in: image)
    }

    func testCodeDetectionReturnsOnTinyImage() async throws {
        let image = try pixel()
        _ = try? await QRCodeTool.decode(image)
    }

    func testRunnerPassesTheErrorOn() async {
        do {
            _ = try await VisionRunner.run { () throws -> Int in throw URLError(.badURL) }
            XCTFail("expected an error")
        } catch {
            XCTAssertEqual((error as? URLError)?.code, .badURL)
        }
    }
}
