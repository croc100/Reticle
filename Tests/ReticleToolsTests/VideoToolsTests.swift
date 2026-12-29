import AVFoundation
import ImageIO
@testable import ReticleTools
import XCTest

final class VideoToolsTests: XCTestCase {

    private var folder = FileManager.default.temporaryDirectory

    override func setUpWithError() throws {
        folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws {
        try FileManager.default.removeItem(at: folder)
    }

    /// Two seconds of 320 by 240 video.
    private func makeVideo() async throws -> URL {
        let url = folder.appendingPathComponent("source.mov")
        let writer = try AVAssetWriter(outputURL: url, fileType: .mov)
        let input = AVAssetWriterInput(mediaType: .video, outputSettings: [
            AVVideoCodecKey: AVVideoCodecType.h264, AVVideoWidthKey: 320, AVVideoHeightKey: 240,
        ])
        let adaptor = AVAssetWriterInputPixelBufferAdaptor(assetWriterInput: input, sourcePixelBufferAttributes: nil)
        writer.add(input)
        XCTAssertTrue(writer.startWriting())
        writer.startSession(atSourceTime: .zero)
        for index in 0..<20 {
            while !input.isReadyForMoreMediaData { try await Task.sleep(nanoseconds: 5_000_000) }
            var buffer: CVPixelBuffer?
            CVPixelBufferCreate(nil, 320, 240, kCVPixelFormatType_32BGRA, nil, &buffer)
            adaptor.append(try XCTUnwrap(buffer), withPresentationTime: CMTime(value: CMTimeValue(index), timescale: 10))
        }
        input.markAsFinished()
        writer.endSession(atSourceTime: CMTime(value: 20, timescale: 10))
        await writer.finishWriting()
        XCTAssertEqual(writer.status, .completed)
        return url
    }

    func testGIFHasFramesAndLength() async throws {
        let source = try await makeVideo()
        let output = folder.appendingPathComponent("out.gif")
        try await VideoTools.convert(source, to: output, format: .gif, size: .p320) { _ in }
        let image = try XCTUnwrap(CGImageSourceCreateWithURL(output as CFURL, nil))
        XCTAssertEqual(CGImageSourceGetCount(image), 24)
    }

    func testMP4ReplacesAnExistingFile() async throws {
        let source = try await makeVideo()
        let output = folder.appendingPathComponent("out.mp4")
        try Data([0]).write(to: output)
        try await VideoTools.convert(source, to: output, format: .h264, size: .original) { _ in }
        let seconds = try await AVURLAsset(url: output).load(.duration).seconds
        XCTAssertEqual(seconds, 2, accuracy: 0.2)
    }

    func testFailureLeavesTheOldFileAlone() async throws {
        let source = folder.appendingPathComponent("not-a-video.mov")
        try Data("text".utf8).write(to: source)
        let output = folder.appendingPathComponent("out.mp4")
        try Data([7]).write(to: output)
        do {
            try await VideoTools.convert(source, to: output, format: .h264, size: .original) { _ in }
            XCTFail("expected an error")
        } catch {}
        XCTAssertEqual(try Data(contentsOf: output), Data([7]))
    }

    func testThumbnailSheetSize() async throws {
        let sheet = try await VideoTools.thumbnailSheet(
            makeVideo(), columns: 3, rows: 2, cellHeight: 120, spacing: 10)
        XCTAssertEqual([sheet.width, sheet.height], [3 * 160 + 40, 2 * 120 + 30])
    }

    func testTimeLabel() {
        XCTAssertEqual(VideoTools.timeLabel(7.9), "0:07")
        XCTAssertEqual(VideoTools.timeLabel(3_725), "1:02:05")
    }
}
