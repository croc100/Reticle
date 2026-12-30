import AVFoundation
import CoreText
import Foundation
import ImageIO
import UniformTypeIdentifiers

/// Converts videos and makes preview sheets of them.
public enum VideoTools {

    public enum Format: String, CaseIterable, Sendable {
        case h264, hevc, gif

        public var title: String {
            switch self {
            case .h264: return "MP4 (H.264)"
            case .hevc: return "MP4 (HEVC, smaller)"
            case .gif: return "GIF"
            }
        }

        public var fileExtension: String { self == .gif ? "gif" : "mp4" }

        /// The sizes this format can be written in.
        public var sizes: [Size] {
            switch self {
            case .h264: return [.original, .p1080, .p720, .p480]
            case .hevc: return [.original, .p1080]
            case .gif: return [.p720, .p480, .p320]
            }
        }
    }

    public enum Size: Int, CaseIterable, Sendable {
        case original = 0, p1080 = 1080, p720 = 720, p480 = 480, p320 = 320

        public var title: String { self == .original ? "Original size" : "\(rawValue)p" }
    }

    /// Longest video that becomes a GIF; longer ones run to hundreds of megabytes.
    public static let maximumGIFSeconds = 60.0
    private static let gifFramesPerSecond = 12.0

    // MARK: - Convert

    /// Converts `source` and only replaces `output` once the conversion worked.
    public static func convert(
        _ source: URL, to output: URL, format: Format, size: Size,
        progress: @escaping @Sendable (Double) -> Void
    ) async throws {
        let work = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString)
            .appendingPathExtension(format.fileExtension)
        defer { try? FileManager.default.removeItem(at: work) }

        let asset = AVURLAsset(url: source)
        if format == .gif {
            try await writeGIF(asset, to: work, height: size.rawValue, progress: progress)
        } else {
            try await export(asset, to: work, preset: preset(format, size), progress: progress)
        }
        if FileManager.default.fileExists(atPath: output.path) {
            _ = try FileManager.default.replaceItemAt(output, withItemAt: work)
        } else {
            try FileManager.default.moveItem(at: work, to: output)
        }
    }

    static func preset(_ format: Format, _ size: Size) -> String {
        if format == .hevc {
            return size == .original ? AVAssetExportPresetHEVCHighestQuality : AVAssetExportPresetHEVC1920x1080
        }
        switch size {
        case .original: return AVAssetExportPresetHighestQuality
        case .p1080: return AVAssetExportPreset1920x1080
        case .p720: return AVAssetExportPreset1280x720
        case .p480, .p320: return AVAssetExportPreset640x480
        }
    }

    private static func export(
        _ asset: AVAsset, to output: URL, preset: String,
        progress: @escaping @Sendable (Double) -> Void
    ) async throws {
        guard let session = AVAssetExportSession(asset: asset, presetName: preset) else {
            throw ToolError.video("This video cannot be converted to that format.")
        }
        session.outputURL = output
        session.outputFileType = .mp4
        session.shouldOptimizeForNetworkUse = true

        let ticker = Task {
            while !Task.isCancelled {
                progress(Double(session.progress))
                try? await Task.sleep(nanoseconds: 200_000_000)
            }
        }
        defer { ticker.cancel() }
        await withTaskCancellationHandler {
            await session.export()
        } onCancel: {
            session.cancelExport()
        }
        switch session.status {
        case .completed: return
        case .cancelled: throw CancellationError()
        default: throw ToolError.video(session.error?.localizedDescription ?? "The conversion failed.")
        }
    }

    // MARK: - GIF

    private static func writeGIF(
        _ asset: AVAsset, to output: URL, height: Int,
        progress: @escaping @Sendable (Double) -> Void
    ) async throws {
        let duration = try await seconds(of: asset)
        guard duration <= maximumGIFSeconds else {
            throw ToolError.video(
                "GIFs are limited to \(Int(maximumGIFSeconds)) seconds. Choose MP4 for this video.")
        }
        let count = max(1, Int(duration * gifFramesPerSecond))
        guard let destination = CGImageDestinationCreateWithURL(
            output as CFURL, UTType.gif.identifier as CFString, count, nil)
        else { throw ToolError.writeFailed(output.lastPathComponent) }
        CGImageDestinationSetProperties(destination, [
            kCGImagePropertyGIFDictionary: [kCGImagePropertyGIFLoopCount: 0],
        ] as CFDictionary)

        let generator = frameGenerator(asset, height: height, tolerance: 0.5 / gifFramesPerSecond)
        let delay = duration / Double(count)
        let frameProperties = [
            kCGImagePropertyGIFDictionary: [
                kCGImagePropertyGIFDelayTime: delay,
                kCGImagePropertyGIFUnclampedDelayTime: delay,
            ],
        ] as CFDictionary
        for index in 0..<count {
            try Task.checkCancellation()
            let frame = try await image(from: generator, at: Double(index) * delay)
            // Held as PNG until the end; plain bitmaps would fill the memory.
            guard let data = ImageFile.pngData(frame),
                  let source = CGImageSourceCreateWithData(data as CFData, nil),
                  let packed = CGImageSourceCreateImageAtIndex(source, 0, nil)
            else { throw ToolError.writeFailed(output.lastPathComponent) }
            CGImageDestinationAddImage(destination, packed, frameProperties)
            progress(Double(index + 1) / Double(count))
        }
        guard CGImageDestinationFinalize(destination) else {
            throw ToolError.writeFailed(output.lastPathComponent)
        }
    }

    // MARK: - Preview sheet

    /// Frames spread evenly over the video, in a grid, each marked with its time.
    public static func thumbnailSheet(
        _ source: URL, columns: Int, rows: Int, cellHeight: Int = 270, spacing: Int = 8
    ) async throws -> CGImage {
        guard columns > 0, rows > 0 else { throw ToolError.nothingToDo("Choose at least one frame.") }
        let asset = AVURLAsset(url: source)
        let duration = try await seconds(of: asset)
        let count = columns * rows
        let generator = frameGenerator(asset, height: cellHeight, tolerance: duration / Double(count) / 2)

        var frames: [(image: CGImage, time: Double)] = []
        for index in 0..<count {
            try Task.checkCancellation()
            let time = duration * (Double(index) + 0.5) / Double(count)
            frames.append((try await image(from: generator, at: time), time))
        }
        guard let first = frames.first?.image else { throw ToolError.video("The video has no frames.") }

        let width = columns * first.width + (columns + 1) * spacing
        let height = rows * first.height + (rows + 1) * spacing
        let context = try ImageFile.canvas(width: width, height: height)
        context.setFillColor(CGColor(srgbRed: 0.12, green: 0.12, blue: 0.13, alpha: 1))
        context.fill(CGRect(x: 0, y: 0, width: width, height: height))
        for (index, frame) in frames.enumerated() {
            let cell = CGRect(
                x: spacing + index % columns * (first.width + spacing),
                y: height - (index / columns + 1) * (first.height + spacing),
                width: first.width, height: first.height)
            context.draw(frame.image, in: cell)
            drawLabel(timeLabel(frame.time), in: cell, context: context)
        }
        guard let result = context.makeImage() else { throw ToolError.tooLarge }
        return result
    }

    /// The first picture of a video or GIF, for a thumbnail.
    public static func firstFrame(of url: URL) async throws -> CGImage {
        if url.pathExtension.lowercased() == "gif" { return try ImageFile.load(url) }
        let generator = AVAssetImageGenerator(asset: AVURLAsset(url: url))
        generator.appliesPreferredTrackTransform = true
        return try await generator.image(at: .zero).image
    }

    static func timeLabel(_ seconds: Double) -> String {
        let whole = Int(seconds)
        let (hours, minutes, rest) = (whole / 3600, whole / 60 % 60, whole % 60)
        return hours > 0
            ? String(format: "%d:%02d:%02d", hours, minutes, rest)
            : String(format: "%d:%02d", minutes, rest)
    }

    private static func drawLabel(_ text: String, in cell: CGRect, context: CGContext) {
        let size = max(11, cell.height / 16)
        let attributes: [CFString: Any] = [
            kCTFontAttributeName: CTFontCreateWithName("Menlo" as CFString, size, nil),
            kCTForegroundColorAttributeName: CGColor(srgbRed: 1, green: 1, blue: 1, alpha: 1),
        ]
        guard let string = CFAttributedStringCreate(nil, text as CFString, attributes as CFDictionary) else { return }
        let line = CTLineCreateWithAttributedString(string)
        let width = CTLineGetTypographicBounds(line, nil, nil, nil)
        let box = CGRect(
            x: cell.maxX - width - size * 1.2, y: cell.minY + size * 0.4,
            width: width + size * 0.8, height: size * 1.5)
        context.setFillColor(CGColor(srgbRed: 0, green: 0, blue: 0, alpha: 0.6))
        context.fill(box)
        context.textPosition = CGPoint(x: box.minX + size * 0.4, y: box.minY + size * 0.45)
        CTLineDraw(line, context)
    }

    // MARK: - Reading

    private static func seconds(of asset: AVAsset) async throws -> Double {
        guard try await !asset.loadTracks(withMediaType: .video).isEmpty else {
            throw ToolError.video("This file has no video in it.")
        }
        let duration = try await asset.load(.duration).seconds
        guard duration.isFinite, duration > 0 else {
            throw ToolError.video("The length of this video could not be read.")
        }
        return duration
    }

    private static func frameGenerator(_ asset: AVAsset, height: Int, tolerance: Double) -> AVAssetImageGenerator {
        let generator = AVAssetImageGenerator(asset: asset)
        generator.appliesPreferredTrackTransform = true
        generator.maximumSize = CGSize(width: 0, height: height)
        let slack = CMTime(seconds: tolerance, preferredTimescale: 600)
        generator.requestedTimeToleranceBefore = slack
        generator.requestedTimeToleranceAfter = slack
        return generator
    }

    private static func image(from generator: AVAssetImageGenerator, at seconds: Double) async throws -> CGImage {
        try await generator.image(at: CMTime(seconds: seconds, preferredTimescale: 600)).image
    }
}
