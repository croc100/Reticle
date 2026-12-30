import AVFoundation
import CoreMedia
import CoreGraphics
import Foundation

/// Writes a sequence of `CMSampleBuffer` video frames to an H.264 MP4 file.
///
/// Usage:
/// ```swift
/// let encoder = try MP4Encoder(outputURL: url, size: size, fps: 30)
/// encoder.append(sampleBuffer)   // call from SCStreamOutput callback
/// try await encoder.finish()
/// ```
final class MP4Encoder {

    // MARK: - Private

    private let writer: AVAssetWriter
    private let videoInput: AVAssetWriterInput
    private let audioInput: AVAssetWriterInput?
    private var hasStarted = false
    private var lastFrameTime = CMTime.zero

    static let audioSampleRate = 48_000
    static let audioChannels = 2

    // MARK: - Init

    /// - Parameters:
    ///   - outputURL: Destination `.mp4` file. Must not already exist.
    ///   - size: Frame dimensions in pixels.
    ///   - fps: Target frame rate (used for time-scale only; actual timing comes from sample buffers).
    ///   - recordsAudio: Adds a sound track, fed through ``appendAudio(_:)``.
    init(outputURL: URL, size: CGSize, fps: Int, recordsAudio: Bool = false) throws {
        // Remove stale file if present (previous aborted recording)
        try? FileManager.default.removeItem(at: outputURL)

        writer = try AVAssetWriter(outputURL: outputURL, fileType: .mp4)

        let settings: [String: Any] = [
            AVVideoCodecKey:                AVVideoCodecType.h264,
            AVVideoWidthKey:                Int(size.width),
            AVVideoHeightKey:               Int(size.height),
            AVVideoCompressionPropertiesKey: [
                AVVideoAverageBitRateKey:   Self.bitRate(for: size),
                AVVideoProfileLevelKey:     AVVideoProfileLevelH264HighAutoLevel,
                AVVideoMaxKeyFrameIntervalKey: fps,      // keyframe once per second
            ],
        ]
        videoInput = AVAssetWriterInput(mediaType: .video, outputSettings: settings)
        videoInput.expectsMediaDataInRealTime = true
        writer.add(videoInput)

        if recordsAudio {
            let input = AVAssetWriterInput(mediaType: .audio, outputSettings: [
                AVFormatIDKey: kAudioFormatMPEG4AAC,
                AVSampleRateKey: Self.audioSampleRate,
                AVNumberOfChannelsKey: Self.audioChannels,
                AVEncoderBitRateKey: 160_000,
            ])
            input.expectsMediaDataInRealTime = true
            writer.add(input)
            audioInput = input
        } else {
            audioInput = nil
        }
    }

    /// 8 Mbps suits 1080p screen content; larger frames get proportionally more.
    static func bitRate(for size: CGSize) -> Int {
        let ratio = (size.width * size.height) / (1920 * 1080)
        return Int(8_000_000 * min(4, max(1, ratio)))
    }

    // MARK: - Append

    /// Feed a raw video sample buffer from `SCStreamOutput`.
    /// Thread-safe — can be called from the SCStream callback queue.
    func append(_ sampleBuffer: CMSampleBuffer) {
        if !hasStarted {
            let pts = CMSampleBufferGetPresentationTimeStamp(sampleBuffer)
            writer.startWriting()
            writer.startSession(atSourceTime: pts)
            hasStarted = true
        }
        guard videoInput.isReadyForMoreMediaData else { return }
        if videoInput.append(sampleBuffer) {
            lastFrameTime = CMSampleBufferGetPresentationTimeStamp(sampleBuffer)
        }
    }

    /// Feed sound from `SCStreamOutput`, on the same queue as the picture.
    /// Sound from before the first frame is dropped.
    func appendAudio(_ sampleBuffer: CMSampleBuffer) {
        guard hasStarted, let audioInput, audioInput.isReadyForMoreMediaData,
              sampleBuffer.isValid, CMSampleBufferDataIsReady(sampleBuffer) else { return }
        audioInput.append(sampleBuffer)
    }

    // MARK: - Finish

    /// Finalizes the file. Call once on stop. Returns the output URL.
    ///
    /// `endTime` is when the recording stopped. ScreenCaptureKit sends nothing
    /// while the screen stands still, so without it the video would end at the
    /// last change.
    func finish(endTime: CMTime) async throws -> URL {
        guard hasStarted else {
            throw RecordingError.encoderFailure("No frames were written.")
        }
        videoInput.markAsFinished()
        audioInput?.markAsFinished()
        if endTime > lastFrameTime, writer.status == .writing { writer.endSession(atSourceTime: endTime) }
        await writer.finishWriting()
        if let error = writer.error {
            throw RecordingError.encoderFailure(error.localizedDescription)
        }
        return writer.outputURL
    }
}
