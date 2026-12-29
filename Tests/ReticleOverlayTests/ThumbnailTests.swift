import AppKit
import XCTest
@testable import ReticleOverlay

@MainActor
final class ThumbnailTests: XCTestCase {

    func testLongCapturesFitTheScreen() {
        XCTAssertEqual(ThumbnailController.thumbnailSize(width: 2400, height: 1200),
                       CGSize(width: 240, height: 120))
        XCTAssertEqual(ThumbnailController.thumbnailSize(width: 1000, height: 20000),
                       CGSize(width: 48, height: 240))
    }

    /// Red on top, blue below; the preview has to show it that way up.
    func testPreviewIsNotUpsideDown() throws {
        let context = try XCTUnwrap(CGContext(
            data: nil, width: 100, height: 100, bitsPerComponent: 8, bytesPerRow: 0,
            space: CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
        context.setFillColor(red: 0, green: 0, blue: 1, alpha: 1)
        context.fill(CGRect(x: 0, y: 0, width: 100, height: 50))
        context.setFillColor(red: 1, green: 0, blue: 0, alpha: 1)
        context.fill(CGRect(x: 0, y: 50, width: 100, height: 50))
        let image = try XCTUnwrap(context.makeImage())

        let view = ThumbnailHostingView(
            image: image, size: CGSize(width: 100, height: 100), savedURL: nil,
            onTap: {}, onOpenInEditor: { _ in })
        let bitmap = try XCTUnwrap(view.bitmapImageRepForCachingDisplay(in: view.bounds))
        view.cacheDisplay(in: view.bounds, to: bitmap)

        // NSBitmapImageRep counts rows from the top.
        let top = try XCTUnwrap(bitmap.colorAt(x: bitmap.pixelsWide / 2, y: bitmap.pixelsHigh / 4))
        let bottom = try XCTUnwrap(bitmap.colorAt(x: bitmap.pixelsWide / 2, y: bitmap.pixelsHigh * 3 / 4))
        XCTAssertGreaterThan(top.redComponent, top.blueComponent)
        XCTAssertGreaterThan(bottom.blueComponent, bottom.redComponent)
    }
}
