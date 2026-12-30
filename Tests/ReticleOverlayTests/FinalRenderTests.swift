import AppKit
import CoreImage
import CoreVideo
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

    /// Handles and clicks have to turn the way the drawing does.
    func testRotationMatchesTheDrawing() {
        let center = NSPoint(x: 40, y: 30), point = NSPoint(x: 40, y: 2)
        for angle in [CGFloat.pi / 2, 0.4, -1.1] {
            let turn = NSAffineTransform()
            turn.translateX(by: center.x, yBy: center.y)
            turn.rotate(byRadians: angle)
            turn.translateX(by: -center.x, yBy: -center.y)
            let drawn = turn.transform(point)
            let handle = Rotation.rotate(point, around: center, by: angle)
            XCTAssertEqual(handle.x, drawn.x, accuracy: 0.001)
            XCTAssertEqual(handle.y, drawn.y, accuracy: 0.001)
        }
        XCTAssertGreaterThan(Rotation.rotate(point, around: center, by: .pi / 2).x, center.x)
    }

    func testTheEditorOffersNoRegionTools() {
        let model = OverlayViewModel()
        XCTAssertTrue(model.offers(.region))
        model.isEditor = true
        XCTAssertFalse(model.offers(.region))
        XCTAssertTrue(model.offers(.crop))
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

    /// The path a real capture takes: screen pixel buffer → CIImage → CGImage.
    /// The buffer's first row is the top of the screen.
    func testSameForAScreenPixelBuffer() throws {
        var created: CVPixelBuffer?
        CVPixelBufferCreate(nil, 100, 100, kCVPixelFormatType_32BGRA, nil, &created)
        let buffer = try XCTUnwrap(created)
        CVPixelBufferLockBaseAddress(buffer, [])
        let base = try XCTUnwrap(CVPixelBufferGetBaseAddress(buffer))
        let stride = CVPixelBufferGetBytesPerRow(buffer)
        for y in 0..<100 {
            for x in 0..<100 {
                let bgra: [UInt8] = y < 20 ? [0, 0, 255, 255] : [0, 255, 0, 255]
                for (i, value) in bgra.enumerated() {
                    base.storeBytes(of: value, toByteOffset: y * stride + x * 4 + i, as: UInt8.self)
                }
            }
        }
        CVPixelBufferUnlockBaseAddress(buffer, [])

        let source = CIImage(cvPixelBuffer: buffer)
        let image = try XCTUnwrap(CIContext().createCGImage(source, from: source.extent))
        // Saved whole, it is the right way up …
        let whole = try color(image, x: 50, y: 10)
        XCTAssertGreaterThan(whole.redComponent, whole.greenComponent)
        // … and so is a selection from it.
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

    /// Stripes under a blur that reaches the edge of the image must be gone there
    /// too; a blur that fades out at the edge lets text be read through it.
    func testBlurHidesUpToTheEdge() throws {
        let context = try XCTUnwrap(CGContext(
            data: nil, width: 100, height: 100, bitsPerComponent: 8, bytesPerRow: 0,
            space: CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
        context.setFillColor(red: 1, green: 1, blue: 1, alpha: 1)
        context.fill(CGRect(x: 0, y: 0, width: 100, height: 100))
        context.setFillColor(red: 0, green: 0, blue: 0, alpha: 1)
        for x in stride(from: 0, to: 100, by: 10) { context.fill(CGRect(x: x, y: 0, width: 5, height: 100)) }
        let model = OverlayViewModel()
        model.annotations = [BlurAnnotation(rect: NSRect(x: 0, y: 40, width: 100, height: 60), radius: 20)]
        let result = try XCTUnwrap(model.renderFinalImage(
            baseCGImage: try XCTUnwrap(context.makeImage()),
            selectionRect: NSRect(x: 0, y: 0, width: 100, height: 100), scaleFactor: 1))
        for y in [42, 70, 98] {
            let dark = try color(result, x: 52, y: y).redComponent
            let light = try color(result, x: 57, y: y).redComponent
            XCTAssertEqual(dark, light, accuracy: 0.04, "stripes show at row \(y)")
        }
    }

    /// Turned a quarter, a wide bar stands upright; the file has to agree.
    func testRotatedBlackoutCoversWhatTheScreenShowed() throws {
        let model = OverlayViewModel()
        let bar = BlackoutAnnotation(rect: NSRect(x: 10, y: 45, width: 80, height: 10))
        bar.rotation = .pi / 2
        model.annotations = [bar]
        let result = try XCTUnwrap(model.renderFinalImage(
            baseCGImage: makeImage(),
            selectionRect: NSRect(x: 0, y: 0, width: 100, height: 100), scaleFactor: 1))
        XCTAssertLessThan(try color(result, x: 50, y: 80).greenComponent, 0.1)
        XCTAssertGreaterThan(try color(result, x: 20, y: 50).greenComponent, 0.5)
    }

    func testUndoTakesBackAMove() {
        let model = OverlayViewModel()
        let box = BlackoutAnnotation(rect: NSRect(x: 0, y: 0, width: 10, height: 10))
        model.addAnnotation(box)
        model.pushUndo()
        box.rect.origin.x = 50
        model.undo()
        XCTAssertEqual(box.rect.minX, 0)
        XCTAssertEqual(model.annotations.count, 1)
        model.redo()
        XCTAssertEqual(box.rect.minX, 50)
    }
}
