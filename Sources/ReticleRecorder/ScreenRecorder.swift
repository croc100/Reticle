import ScreenCaptureKit
import CoreMedia
import CoreGraphics
import AVFoundation
import Foundation
import ReticleCapture
import ReticleCore

// MARK: - ScreenRecorder

/// Records a region of the screen (or the full display) to MP4 or GIF.
///
/// Lifecycle:
/// ```
/// let recorder = ScreenRecorder()
/// try await recorder.start(config:)
/// // … user clicks "Stop" …
/// let url = try await recorder.stop()
/// ```
@MainActor
public final class ScreenRecorder: NSObject {

    // MARK: - Public state

    public private(set) var state: RecordingState = .idle
    /// Elapsed recording time, updated every second on the main actor.
    public private(set) var elapsedSeconds: Int = 0

    /// Called when a recording ends without ``stop()`` being called: the GIF
    /// length limit was reached, or the system ended the stream.
    public var onEndedByItself: ((Result<URL, any Error>) -> Void)?

    // MARK: - Private (main-actor isolated)

    private var stream: SCStream?
    private var config: RecordingConfig?
    private var timer: Task<Void, Never>?
    private var finishing: Task<URL, any Error>?
    private let callbackQueue = DispatchQueue(label: "com.reticle.recorder", qos: .userInitiated)

    // Encoders are accessed from the SCStream callback (nonisolated) and from
    // main-actor methods. All access is serialized via encoderLock.
    nonisolated private let encoderLock = NSLock()
    nonisolated(unsafe) private var mp4Encoder: MP4Encoder?
    nonisolated(unsafe) private var gifEncoder: GIFEncoder?

    // MARK: - Start

    /// Begins recording with the provided configuration.
    public func start(config: RecordingConfig) async throws {
        guard state.canStart else { throw RecordingError.alreadyRecording }
        self.config = config
        state = .recording
        elapsedSeconds = 0
        do {
            try await startStream(config: config)
        } catch {
            discardEncoders()
            state = .idle
            throw error
        }
        // Elapsed-time ticker
        timer = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(1))
                await MainActor.run { self?.elapsedSeconds += 1 }
            }
        }
    }

    private func startStream(config: RecordingConfig) async throws {
        let content = try await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: true)
        guard let display = Self.display(for: config.captureRect, in: content.displays) else {
            throw RecordingError.noDisplay
        }
        guard let geometry = RecordingGeometry(
            captureRect: config.captureRect,
            displayFrame: display.appKitFrame,
            scale: display.backingScaleFactor,
            limits: config.format == .gif ? .gif : .mp4
        ) else {
            throw RecordingError.areaTooSmall
        }

        let fps = config.format == .gif ? min(config.fps, GIFEncoder.maximumFPS) : config.fps
        let streamConfig = SCStreamConfiguration()
        streamConfig.minimumFrameInterval = CMTime(value: 1, timescale: CMTimeScale(max(1, fps)))
        streamConfig.showsCursor = true
        streamConfig.pixelFormat = kCVPixelFormatType_32BGRA
        streamConfig.scalesToFit = true
        if let sourceRect = geometry.sourceRect { streamConfig.sourceRect = sourceRect }
        streamConfig.width = geometry.width
        streamConfig.height = geometry.height

        var soundOutput: SCStreamOutputType?
        if config.format == .mp4, config.sound == .microphone, #available(macOS 15, *) {
            guard await AVCaptureDevice.requestAccess(for: .audio) else { throw RecordingError.microphoneDenied }
            streamConfig.captureMicrophone = true
            soundOutput = .microphone
        }
        if config.format == .mp4, config.sound == .system {
            streamConfig.capturesAudio = true
            soundOutput = .audio
            streamConfig.sampleRate = MP4Encoder.audioSampleRate
            streamConfig.channelCount = MP4Encoder.audioChannels
            // Not Reticle's own shutter.
            streamConfig.excludesCurrentProcessAudio = true
        }

        // Create the encoder first, then assign it under the lock.
        switch config.format {
        case .mp4:
            let encoder = try MP4Encoder(
                outputURL: config.outputURL,
                size: CGSize(width: geometry.width, height: geometry.height),
                fps: fps,
                recordsAudio: soundOutput != nil)
            encoderLock.withLock { mp4Encoder = encoder }
        case .gif:
            let encoder = GIFEncoder(outputURL: config.outputURL)
            encoderLock.withLock { gifEncoder = encoder }
        }

        let filter = await SCContentFilter.display(display, from: content.windows)
        let scStream = SCStream(filter: filter, configuration: streamConfig, delegate: self)
        try scStream.addStreamOutput(self, type: .screen, sampleHandlerQueue: callbackQueue)
        if let soundOutput {
            // The same queue as the picture, so the encoder is only used from one.
            try scStream.addStreamOutput(self, type: soundOutput, sampleHandlerQueue: callbackQueue)
        }
        try await scStream.startCapture()
        stream = scStream
    }

    /// The display showing most of `rect`, or the one the pointer is on.
    private static func display(for rect: CGRect?, in displays: [SCDisplay]) -> SCDisplay? {
        guard let rect else {
            let pointer = DisplayLayout.displayUnderPointer()
            return displays.first { $0.displayID == pointer } ?? displays.first
        }
        func overlap(_ display: SCDisplay) -> CGFloat {
            let shared = display.appKitFrame.intersection(rect)
            return shared.isNull ? 0 : shared.width * shared.height
        }
        return displays.max { overlap($0) < overlap($1) }
    }

    private func discardEncoders() {
        encoderLock.withLock {
            mp4Encoder = nil
            gifEncoder = nil
        }
    }

    // MARK: - Stop

    /// Whether a recording is being stopped or written. True from the moment
    /// ``stop()`` is called, so only one caller deals with the finished file.
    public var isEncoding: Bool {
        if case .encoding = state { return true }
        return finishing != nil
    }

    /// Stops recording and encodes the output file. Called again while that is
    /// under way, it waits for the same file.
    /// - Returns: The URL of the finished file.
    @discardableResult
    public func stop() async throws -> URL {
        if let finishing { return try await finishing.value }
        let task = Task { try await finishRecording() }
        finishing = task
        defer { finishing = nil }
        return try await task.value
    }

    private func finishRecording() async throws -> URL {
        guard case .recording = state else {
            throw RecordingError.encoderFailure("stop() called while not recording.")
        }
        state = .encoding
        timer?.cancel()
        timer = nil

        // Stop SCStream
        if let stream {
            try? await stream.stopCapture()
            self.stream = nil
        }

        // Encode output (copy references under lock, then finalize outside the lock)
        let mp4 = encoderLock.withLock { mp4Encoder }
        let gif  = encoderLock.withLock { gifEncoder }
        encoderLock.withLock { mp4Encoder = nil; gifEncoder = nil }

        let url: URL
        do {
            if let encoder = mp4 {
                url = try await encoder.finish(endTime: CMClockGetTime(CMClockGetHostTimeClock()))
            } else if let encoder = gif {
                // Takes seconds for a long recording, which the main thread must not
                // wait for. The queue the frames arrived on, so none is still being added.
                let endTime = CMClockGetTime(CMClockGetHostTimeClock()).seconds
                url = try await withCheckedThrowingContinuation { continuation in
                    callbackQueue.async {
                        continuation.resume(with: Result { try encoder.finish(endTime: endTime) })
                    }
                }
            } else {
                throw RecordingError.encoderFailure("No encoder active.")
            }
        } catch {
            state = .failed(error)
            throw error
        }

        state = .done(url)
        return url
    }

    // MARK: - Cancel

    /// Ends the recording and throws away what was recorded.
    public func cancel() {
        guard case .recording = state else { return }
        // Not idle until the stream has stopped, so a new recording cannot
        // start while this one is still delivering frames.
        state = .encoding
        timer?.cancel()
        timer = nil
        Task {
            try? await stream?.stopCapture()
            stream = nil
            discardEncoders()
            if let url = config?.outputURL { try? FileManager.default.removeItem(at: url) }
            state = .idle
        }
    }

    /// Finishes a recording nobody asked to stop, keeping what was recorded.
    private func endByItself() async {
        guard case .recording = state, !isEncoding else { return }
        do {
            let url = try await stop()
            onEndedByItself?(.success(url))
        } catch {
            onEndedByItself?(.failure(error))
        }
    }
}

// MARK: - SCStreamOutput

extension ScreenRecorder: SCStreamOutput {
    nonisolated public func stream(
        _ stream: SCStream,
        didOutputSampleBuffer sampleBuffer: CMSampleBuffer,
        of type: SCStreamOutputType
    ) {
        guard type == .screen else {
            encoderLock.withLock { mp4Encoder }?.appendAudio(sampleBuffer)
            return
        }
        // Idle and blank updates carry no picture, and one of them appended to
        // the writer fails the whole file.
        guard sampleBuffer.isValid, sampleBuffer.imageBuffer != nil else { return }

        // Copy references under lock, then use outside the lock
        let mp4 = encoderLock.withLock { mp4Encoder }
        let gif  = encoderLock.withLock { gifEncoder }

        if let encoder = mp4 {
            encoder.append(sampleBuffer)
        } else if let encoder = gif {
            // Extract CGImage from pixel buffer for GIF
            guard
                let pixelBuffer = sampleBuffer.imageBuffer,
                let image = cgImage(from: pixelBuffer)
            else { return }
            do {
                try encoder.append(image, at: sampleBuffer.presentationTimeStamp.seconds)
            } catch {
                // Length limit reached.
                Task { @MainActor [weak self] in await self?.endByItself() }
            }
        }
    }

    /// Convert a `CVPixelBuffer` (BGRA) to a `CGImage`.
    nonisolated private func cgImage(from pixelBuffer: CVPixelBuffer) -> CGImage? {
        CVPixelBufferLockBaseAddress(pixelBuffer, .readOnly)
        defer { CVPixelBufferUnlockBaseAddress(pixelBuffer, .readOnly) }

        let w = CVPixelBufferGetWidth(pixelBuffer)
        let h = CVPixelBufferGetHeight(pixelBuffer)
        let bpr = CVPixelBufferGetBytesPerRow(pixelBuffer)
        guard let base = CVPixelBufferGetBaseAddress(pixelBuffer) else { return nil }

        let space = CGColorSpaceCreateDeviceRGB()
        guard let ctx = CGContext(
            data: base,
            width: w, height: h,
            bitsPerComponent: 8,
            bytesPerRow: bpr,
            space: space,
            bitmapInfo: CGImageAlphaInfo.noneSkipFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue
        ) else { return nil }

        return ctx.makeImage()
    }
}

// MARK: - SCStreamDelegate

extension ScreenRecorder: SCStreamDelegate {
    nonisolated public func stream(_ stream: SCStream, didStopWithError error: any Error) {
        Task { @MainActor [weak self] in await self?.endByItself() }
    }
}
