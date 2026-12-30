import CoreGraphics
@testable import ReticleTools
import XCTest

final class ImageToolsTests: XCTestCase {

    private typealias Pixel = [UInt8]
    private let red: Pixel = [255, 0, 0, 255]
    private let green: Pixel = [0, 255, 0, 255]
    private let blue: Pixel = [0, 0, 255, 255]
    private let clear: Pixel = [0, 0, 0, 0]

    private func solid(_ pixel: Pixel, _ width: Int, _ height: Int) throws -> CGImage {
        let context = try ImageFile.canvas(width: width, height: height)
        context.setFillColor(CGColor(
            srgbRed: CGFloat(pixel[0]) / 255, green: CGFloat(pixel[1]) / 255,
            blue: CGFloat(pixel[2]) / 255, alpha: 1))
        context.fill(CGRect(x: 0, y: 0, width: width, height: height))
        return try XCTUnwrap(context.makeImage())
    }

    /// Reads a pixel counted from the top left.
    private func pixel(_ image: CGImage, _ left: Int, _ top: Int) throws -> Pixel {
        let context = try ImageFile.canvas(width: image.width, height: image.height)
        context.draw(image, in: CGRect(x: 0, y: 0, width: image.width, height: image.height))
        let data = try XCTUnwrap(context.data)
        let start = top * context.bytesPerRow + left * 4
        return (0..<4).map { data.load(fromByteOffset: start + $0, as: UInt8.self) }
    }

    // MARK: - Combine

    func testVerticalOrderAndGap() throws {
        let result = try ImageCombiner.combine(
            [solid(red, 10, 10), solid(blue, 6, 10)], axis: .vertical, spacing: 4)
        XCTAssertEqual([result.width, result.height], [10, 24])
        XCTAssertEqual(try pixel(result, 1, 1), red)
        XCTAssertEqual(try pixel(result, 1, 12), clear)
        XCTAssertEqual(try pixel(result, 1, 20), blue)
        XCTAssertEqual(try pixel(result, 9, 20), clear)
    }

    func testHorizontalAlignment() throws {
        let images = try [solid(red, 10, 10), solid(blue, 10, 4)]
        let start = try ImageCombiner.combine(images, axis: .horizontal, alignment: .start)
        XCTAssertEqual([start.width, start.height], [20, 10])
        XCTAssertEqual(try pixel(start, 15, 1), blue)
        XCTAssertEqual(try pixel(start, 15, 8), clear)
        let end = try ImageCombiner.combine(images, axis: .horizontal, alignment: .end)
        XCTAssertEqual(try pixel(end, 15, 1), clear)
        XCTAssertEqual(try pixel(end, 15, 8), blue)
    }

    func testCombineNeedsAnImage() {
        XCTAssertThrowsError(try ImageCombiner.combine([], axis: .vertical))
    }

    // MARK: - Split

    func testSplitRunsFromTopLeftAndKeepsEveryPixel() throws {
        let top = try ImageCombiner.combine([solid(red, 5, 5), solid(green, 6, 5)], axis: .horizontal)
        let image = try ImageCombiner.combine([top, solid(blue, 11, 6)], axis: .vertical)
        let pieces = try ImageSplitter.split(image, columns: 2, rows: 2)
        XCTAssertEqual(pieces.count, 4)
        XCTAssertEqual(try pixel(pieces[0], 1, 1), red)
        XCTAssertEqual(try pixel(pieces[1], 4, 1), green)
        XCTAssertEqual(try pixel(pieces[2], 1, 3), blue)
        XCTAssertEqual(pieces[0].width + pieces[1].width, 11)
        XCTAssertEqual(pieces[0].height + pieces[2].height, 11)
    }

    func testSplitRefusesImpossibleGrids() throws {
        let image = try solid(red, 3, 3)
        XCTAssertThrowsError(try ImageSplitter.split(image, columns: 1, rows: 1))
        XCTAssertThrowsError(try ImageSplitter.split(image, columns: 4, rows: 1))
    }

    // MARK: - Cut out

    func testCutRemovesTheStripAndJoinsTheRest() throws {
        let image = try ImageCombiner.combine(
            [solid(red, 8, 10), solid(green, 8, 6), solid(blue, 8, 10)], axis: .vertical)
        let result = try ImageCutter.cut(image, axis: .vertical, range: 10..<16)
        XCTAssertEqual([result.width, result.height], [8, 20])
        XCTAssertEqual(try pixel(result, 4, 9), red)
        XCTAssertEqual(try pixel(result, 4, 10), blue)
    }

    func testCutAtTheEdgeAndColumns() throws {
        let image = try ImageCombiner.combine([solid(red, 5, 4), solid(blue, 7, 4)], axis: .horizontal)
        let result = try ImageCutter.cut(image, axis: .horizontal, range: -3..<5)
        XCTAssertEqual([result.width, result.height], [7, 4])
        XCTAssertEqual(try pixel(result, 0, 0), blue)
    }

    func testCutRefusesNothingAndEverything() throws {
        let image = try solid(red, 5, 5)
        XCTAssertThrowsError(try ImageCutter.cut(image, axis: .vertical, range: 2..<2))
        XCTAssertThrowsError(try ImageCutter.cut(image, axis: .vertical, range: 0..<5))
    }

    // MARK: - Beautify

    func testBeautifyPadsRoundsAndFills() throws {
        let style = ImageBeautifier.Style(
            padding: 10, cornerRadius: 8, shadow: 0, background: .solid(.init(0, 0, 1)))
        let result = try ImageBeautifier.render(solid(red, 40, 20), style: style, scale: 2)
        XCTAssertEqual([result.width, result.height], [80, 60])
        XCTAssertEqual(try pixel(result, 2, 2), blue)
        XCTAssertEqual(try pixel(result, 40, 30), red)
        XCTAssertEqual(try pixel(result, 20, 20), blue, "the corner is cut away")
    }

    func testBeautifyGradientStartsTopLeft() throws {
        let style = ImageBeautifier.Style(
            padding: 30, cornerRadius: 0, shadow: 0, background: .gradient(.init(1, 0, 0), .init(0, 0, 1)))
        let result = try ImageBeautifier.render(solid(green, 10, 10), style: style)
        let first = try pixel(result, 0, 0)
        let last = try pixel(result, 69, 69)
        XCTAssertGreaterThan(first[0], 240)
        XCTAssertGreaterThan(last[2], 240)
    }

    func testShadowStaysOutsideAClearImage() throws {
        let empty = try XCTUnwrap(ImageFile.canvas(width: 40, height: 40).makeImage())
        let style = ImageBeautifier.Style(padding: 20, cornerRadius: 0, shadow: 10, background: .transparent)
        let result = try ImageBeautifier.render(empty, style: style)
        XCTAssertEqual(try pixel(result, 40, 40), clear)
        XCTAssertGreaterThan(try pixel(result, 40, 63)[3], 0)
    }
}
