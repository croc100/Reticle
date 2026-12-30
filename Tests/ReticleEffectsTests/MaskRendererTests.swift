import XCTest
@testable import ReticleEffects
import ReticleCore

final class MaskRendererTests: XCTestCase {
    func testRenderWithNoMasksReturnsOriginal() throws {
        let renderer = MaskRenderer()
        let image = makeTestImage()
        let result = try renderer.render(image: image, masks: [])
        XCTAssertEqual(result.width, image.width)
        XCTAssertEqual(result.height, image.height)
    }

    /// Stripes under a blur that reaches the edge of the image must be gone there too.
    func testBlurHidesUpToTheEdge() throws {
        let context = try XCTUnwrap(CGContext(
            data: nil, width: 100, height: 100, bitsPerComponent: 8, bytesPerRow: 0,
            space: CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
        context.setFillColor(red: 1, green: 1, blue: 1, alpha: 1)
        context.fill(CGRect(x: 0, y: 0, width: 100, height: 100))
        context.setFillColor(red: 0, green: 0, blue: 0, alpha: 1)
        for x in stride(from: 0, to: 100, by: 10) { context.fill(CGRect(x: x, y: 0, width: 5, height: 100)) }
        let mask = MaskRegion(rule: .rect(CGRect(x: 0, y: 0, width: 100, height: 100)), style: .blur(radius: 20))
        let result = NSBitmapImageRep(cgImage: try MaskRenderer().render(
            image: try XCTUnwrap(context.makeImage()), masks: [mask]))
        for y in [1, 50, 98] {
            let dark = try XCTUnwrap(result.colorAt(x: 52, y: y)).redComponent
            let light = try XCTUnwrap(result.colorAt(x: 57, y: y)).redComponent
            XCTAssertEqual(dark, light, accuracy: 0.04, "stripes show at row \(y)")
        }
    }

    private func makeTestImage() -> CGImage {
        let ctx = CGContext(
            data: nil, width: 100, height: 100,
            bitsPerComponent: 8, bytesPerRow: 0,
            space: CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        )!
        return ctx.makeImage()!
    }
}
