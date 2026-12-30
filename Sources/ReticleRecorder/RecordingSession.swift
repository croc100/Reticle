import Foundation
import CoreGraphics
import AVFoundation

// MARK: - Configuration

/// User-facing recording configuration.
public struct RecordingConfig: Sendable {
    /// Target area in AppKit screen coordinates. Nil = the display the pointer is on.
    public var captureRect: CGRect?
    /// Frames per second. 30 is a good default for screen content.
    public var fps: Int
    /// Output format selection.
    public var format: RecordingFormat
    /// Sound to record. Ignored for GIF.
    public var sound: RecordingSound
    /// Where to save the output file.
    public var outputURL: URL

    public init(
        captureRect: CGRect? = nil,
        fps: Int = 30,
        format: RecordingFormat = .mp4,
        sound: RecordingSound = .none,
        outputURL: URL
    ) {
        self.captureRect = captureRect
        self.fps = fps
        self.format = format
        self.sound = sound
        self.outputURL = outputURL
    }
}

/// What a recording can hear.
public enum RecordingSound: String, Sendable, CaseIterable {
    case none
    /// What the Mac plays.
    case system
    /// Needs macOS 15.
    case microphone

    public static var available: [RecordingSound] {
        if #available(macOS 15, *) { return allCases }
        return [.none, .system]
    }
}

public enum RecordingFormat: String, Sendable, CaseIterable {
    case mp4
    case gif

    public var fileExtension: String { rawValue }
    public var displayName: String {
        switch self {
        case .mp4: return "MP4 (H.264)"
        case .gif: return "GIF (animated)"
        }
    }
}

// MARK: - Session state

public enum RecordingState: Sendable {
    case idle
    case recording
    case encoding
    case done(URL)
    case failed(any Error)

    /// Whether a new recording may begin.  A finished or failed one is no
    /// obstacle: only allowing `idle` meant one recording per launch.
    var canStart: Bool {
        switch self {
        case .idle, .done, .failed:  return true
        case .recording, .encoding:  return false
        }
    }
}

// MARK: - Error types

public enum RecordingError: LocalizedError {
    case permissionDenied
    case microphoneDenied
    case noDisplay
    case alreadyRecording
    case areaTooSmall
    case encoderFailure(String)
    case gifFrameLimitExceeded

    public var errorDescription: String? {
        switch self {
        case .permissionDenied:
            return "Screen Recording permission is required. Grant it in System Settings → Privacy & Security → Screen Recording."
        case .microphoneDenied:
            return "Reticle may not use the microphone. Allow it in System Settings → Privacy & Security → Microphone."
        case .noDisplay:
            return "No display found to record."
        case .alreadyRecording:
            return "A recording is already in progress."
        case .areaTooSmall:
            return "The selected area is too small to record."
        case .encoderFailure(let msg):
            return "Encoder error: \(msg)"
        case .gifFrameLimitExceeded:
            return "GIF recording exceeds the maximum allowed duration (30 s). Stop the recording sooner."
        }
    }
}
