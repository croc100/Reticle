import AppKit
import CoreImage
import XCTest
@testable import ReticleOverlay

/// What comes out has to be what was selected, and effects have to cover what
/// they were drawn over: a mirrored blackout leaves the secret in the file.
@MainActor
final class FinalRenderTests: XCTestCase {

    /// 100×100: red band across the top 20 rows, green below it.
    private func makeImage() throws -> CGImage {
        let context = try XCTUnwrap(CGContext(
            data: nil, width: 100, height: 100, bitsPerComponent: 8, bytesPerRow: 0,
            space: CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
        context.setFillColor(red: 0, green: 1, blue: 0, alpha: 1)
        context.fill(CGRect(x: 0, y: 0, width: 100, height: 100))
        context.setFillColor(red: 1, green: 0, blue: 0, alpha: 1)
        context.fill(CGRect(x: 0, y: 80, width: 100, height: 20))
        return try XCTUnwrap(context.makeImage())
    }

    /// Colour at a position counted from the top left.
    private func color(_ image: CGImage, x: Int, y: Int) throws -> NSColor {
        try XCTUnwrap(NSBitmapImageRep(cgImage: image).colorAt(x: x, y: y))
    }

    func testSelectingTheTopReturnsTheTop() throws {
        let result = try XCTUnwrap(OverlayViewModel().renderFinalImage(
            baseCGImage: makeImage(),
            selectionRect: NSRect(x: 0, y: 0, width: 100, height: 20), scaleFactor: 1))
        XCTAssertEqual(result.height, 20)
        let pixel = try color(result, x: 50, y: 10)
        XCTAssertGreaterThan(pixel.redComponent, pixel.greenComponent)
    }

    func testSameForAnImageMadeByCoreImage() throws {
        let source = CIImage(cgImage: try makeImage())
        let image = try XCTUnwrap(CIContext().createCGImage(source, from: source.extent))
        let result = try XCTUnwrap(OverlayViewModel().renderFinalImage(
            baseCGImage: image,
            selectionRect: NSRect(x: 0, y: 0, width: 100, height: 20), scaleFactor: 1))
        let pixel = try color(result, x: 50, y: 10)
        XCTAssertGreaterThan(pixel.redComponent, pixel.greenComponent)
    }

    func testBlackoutCoversWhatItWasDrawnOver() throws {
        let model = OverlayViewModel()
        model.annotations = [BlackoutAnnotation(rect: NSRect(x: 0, y: 0, width: 100, height: 20))]
        let result = try XCTUnwrap(model.renderFinalImage(
            baseCGImage: makeImage(),
            selectionRect: NSRect(x: 0, y: 0, width: 100, height: 100), scaleFactor: 1))
        XCTAssertLessThan(try color(result, x: 50, y: 10).redComponent, 0.1)
        XCTAssertGreaterThan(try color(result, x: 50, y: 60).greenComponent, 0.5)
    }

    /// A blur has to be made from the pixels under it, not from their mirror image.
    func testBlurUsesThePixelsUnderIt() throws {
        let model = OverlayViewModel()
        model.annotations = [BlurAnnotation(rect: NSRect(x: 20, y: 0, width: 60, height: 12), radius: 4)]
        let result = try XCTUnwrap(model.renderFinalImage(
            baseCGImage: makeImage(),
            selectionRect: NSRect(x: 0, y: 0, width: 100, height: 100), scaleFactor: 1))
        let pixel = try color(result, x: 50, y: 5)
        XCTAssertGreaterThan(pixel.redComponent, pixel.greenComponent)
    }
}
