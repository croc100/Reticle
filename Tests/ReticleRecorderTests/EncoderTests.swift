import AVFoundation
import CoreGraphics
import CoreMedia
import ImageIO
import XCTest
@testable import ReticleRecorder

final class EncoderTests: XCTestCase {

    private var url = URL(fileURLWithPath: NSTemporaryDirectory())

    override func setUp() {
        super.setUp()
        url = FileManager.default.temporaryDirectory
            .appendingPathComponent("reticle-\(UUID().uuidString)")
    }

    override func tearDown() {
        try? FileManager.default.removeItem(at: url)
        super.tearDown()
    }

    private func makeImage(grey: CGFloat) throws -> CGImage {
        let context = try XCTUnwrap(CGContext(
            data: nil, width: 64, height: 48, bitsPerComponent: 8, bytesPerRow: 0,
            space: CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
        context.setFillColor(red: grey, green: grey, blue: grey, alpha: 1)
        context.fill(CGRect(x: 0, y: 0, width: 64, height: 48))
        return try XCTUnwrap(context.makeImage())
    }

    private func makeSample(at time: CMTime) throws -> CMSampleBuffer {
        var pixels: CVPixelBuffer?
        CVPixelBufferCreate(nil, 320, 240, kCVPixelFormatType_32BGRA,
                            [kCVPixelBufferIOSurfacePropertiesKey: [:]] as CFDictionary, &pixels)
        let buffer = try XCTUnwrap(pixels)
        var format: CMVideoFormatDescription?
        CMVideoFormatDescriptionCreateForImageBuffer(
            allocator: nil, imageBuffer: buffer, formatDescriptionOut: &format)
        var timing = CMSampleTimingInfo(
            duration: .invalid, presentationTimeStamp: time, decodeTimeStamp: .invalid)
        var sample: CMSampleBuffer?
        CMSampleBufferCreateReadyWithImageBuffer(
            allocator: nil, imageBuffer: buffer,
            formatDescription: try XCTUnwrap(format),
            sampleTiming: &timing, sampleBufferOut: &sample)
        return try XCTUnwrap(sample)
    }

    // MARK: - GIF

    func testGIFFramesLastAsLongAsTheyWereOnScreen() throws {
        let encoder = GIFEncoder(outputURL: url)
        try encoder.append(makeImage(grey: 0), at: 10)
        try encoder.append(makeImage(grey: 0.5), at: 10.1)
        try encoder.append(makeImage(grey: 1), at: 12.1)
        _ = try encoder.finish(endTime: 12.6)

        let source = try XCTUnwrap(CGImageSourceCreateWithURL(url as CFURL, nil))
        XCTAssertEqual(CGImageSourceGetCount(source), 3)
        for (index, expected) in [0.1, 2.0, 0.5].enumerated() {
            let properties = CGImageSourceCopyPropertiesAtIndex(source, index, nil) as? [CFString: Any]
            let gif = try XCTUnwrap(properties?[kCGImagePropertyGIFDictionary] as? [CFString: Any])
            let delay = try XCTUnwrap(gif[kCGImagePropertyGIFUnclampedDelayTime] as? Double)
            XCTAssertEqual(delay, expected, accuracy: 0.011, "frame \(index)")
        }
    }

    func testGIFStopsAtItsLengthLimit() throws {
        let encoder = GIFEncoder(outputURL: url, maxDurationSeconds: 5)
        try encoder.append(makeImage(grey: 0), at: 100)
        try encoder.append(makeImage(grey: 0), at: 105)
        XCTAssertThrowsError(try encoder.append(makeImage(grey: 0), at: 105.1))
    }

    func testEmptyGIFThrows() {
        XCTAssertThrowsError(try GIFEncoder(outputURL: url).finish(endTime: 0))
    }

    // MARK: - MP4

    func testMP4IsWrittenAndPlayable() async throws {
        let encoder = try MP4Encoder(
            outputURL: url, size: CGSize(width: 320, height: 240), fps: 30)
        for frame in 0..<10 {
            encoder.append(try makeSample(at: CMTime(value: CMTimeValue(300 + frame), timescale: 30)))
            try await Task.sleep(nanoseconds: 20_000_000)
        }
        _ = try await encoder.finish()

        let asset = AVURLAsset(url: url, options: [AVURLAssetOverrideMIMETypeKey: "video/mp4"])
        let tracks = try await asset.loadTracks(withMediaType: .video)
        let track = try XCTUnwrap(tracks.first)
        let size = try await track.load(.naturalSize)
        XCTAssertEqual(size, CGSize(width: 320, height: 240))
    }

    func testBitRateGrowsWithTheFrameButIsBounded() {
        XCTAssertEqual(MP4Encoder.bitRate(for: CGSize(width: 640, height: 480)), 8_000_000)
        XCTAssertEqual(MP4Encoder.bitRate(for: CGSize(width: 1920, height: 1080)), 8_000_000)
        XCTAssertEqual(MP4Encoder.bitRate(for: CGSize(width: 4096, height: 4096)), 32_000_000)
    }
}
