import CoreGraphics
import Foundation
import ImageIO
import UniformTypeIdentifiers

/// Encodes captured frames into an animated GIF.
///
/// Frames wait for the end of the recording as PNG rather than as bitmaps: a
/// 30-second recording held uncompressed runs to gigabytes.
///
/// ScreenCaptureKit only delivers a frame when something on screen changed, so
/// each frame is shown for as long as it really was on screen.  A fixed delay
/// would play every pause back in an instant.
///
/// Unchecked because the recorder only uses it from its callback queue.
final class GIFEncoder: @unchecked Sendable {

    /// Frames per second worth putting in a GIF; more only makes it bigger.
    static let maximumFPS = 15

    private struct Frame {
        let png: Data
        let time: TimeInterval
    }

    private let outputURL: URL
    private let maxDuration: TimeInterval
    /// Shortest delay used.  Browsers treat anything under 0.02 s as 0.1 s.
    private let minimumDelay: TimeInterval = 0.02
    private var frames: [Frame] = []

    init(outputURL: URL, maxDurationSeconds: Int = 30) {
        self.outputURL = outputURL
        self.maxDuration = TimeInterval(maxDurationSeconds)
    }

    /// Adds a frame that appeared at `time`, in seconds on any steady clock.
    /// - Throws: `RecordingError.gifFrameLimitExceeded` once the cap is reached.
    func append(_ image: CGImage, at time: TimeInterval) throws {
        if let first = frames.first, time - first.time > maxDuration {
            throw RecordingError.gifFrameLimitExceeded
        }
        let buffer = NSMutableData()
        guard let destination = CGImageDestinationCreateWithData(
            buffer, UTType.png.identifier as CFString, 1, nil) else { return }
        CGImageDestinationAddImage(destination, image, nil)
        guard CGImageDestinationFinalize(destination) else { return }
        frames.append(Frame(png: buffer as Data, time: time))
    }

    /// Writes the GIF.  `endTime` is when the recording stopped, on the same
    /// clock as the frames, and decides how long the last one is shown.
    func finish(endTime: TimeInterval) throws -> URL {
        guard let first = frames.first else {
            throw RecordingError.encoderFailure("No GIF frames to write.")
        }
        try? FileManager.default.removeItem(at: outputURL)
        guard let destination = CGImageDestinationCreateWithURL(
            outputURL as CFURL, UTType.gif.identifier as CFString, frames.count, nil
        ) else {
            throw RecordingError.encoderFailure("Could not create GIF destination.")
        }

        // Loop count 0 = loop forever.
        CGImageDestinationSetProperties(destination, [
            kCGImagePropertyGIFDictionary: [kCGImagePropertyGIFLoopCount: 0],
        ] as CFDictionary)

        let end = min(endTime, first.time + maxDuration)
        for (index, frame) in frames.enumerated() {
            let next = index + 1 < frames.count ? frames[index + 1].time : end
            let delay = max(minimumDelay, next - frame.time)
            guard let source = CGImageSourceCreateWithData(frame.png as CFData, nil),
                  let image = CGImageSourceCreateImageAtIndex(source, 0, nil) else {
                throw RecordingError.encoderFailure("A GIF frame could not be read back.")
            }
            CGImageDestinationAddImage(destination, image, [
                kCGImagePropertyGIFDictionary: [
                    kCGImagePropertyGIFDelayTime: delay,
                    kCGImagePropertyGIFUnclampedDelayTime: delay,
                ],
            ] as CFDictionary)
        }

        guard CGImageDestinationFinalize(destination) else {
            throw RecordingError.encoderFailure("CGImageDestinationFinalize failed.")
        }
        return outputURL
    }
}
