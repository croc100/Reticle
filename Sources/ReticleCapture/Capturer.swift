import AppKit
import CoreGraphics
import CoreMedia
import ScreenCaptureKit
import ReticleCore
import Foundation

/// The primary capture actor.
///
/// Orchestrates: permission check → display/window discovery → SCStream setup
/// → single-frame extraction → cleanup → Screenshot delivery.
///
/// Requires `com.apple.security.screen-recording` entitlement.
public actor Capturer {
    private let provider: DisplayProvider

    public init() {
        provider = DisplayProvider()
    }

    // MARK: - Public API

    /// Captures according to `mode`, resolving the display or window by ID first.
    ///
    /// Resolution goes through `DisplayProvider`, which queries
    /// `SCShareableContent` — the most expensive call in the capture path.  A
    /// caller that already holds an `SCDisplay` should use ``capture(display:)``.
    ///
    /// Permission is not probed separately here: resolution already fails with
    /// ``CaptureError/permissionDenied`` when access has not been granted, so a
    /// prior `SCShareableContent.current` call only paid for the same answer twice.
    public func capture(mode: CaptureMode) async throws -> Screenshot {
        switch mode {
        case .region(let rect):
            return try await captureRegion(rect)
        case .window(let windowID):
            return try await captureWindow(windowID: windowID)
        case .fullScreen(let displayID):
            return try await captureFullScreen(displayID: displayID)
        }
    }

    // MARK: - Region

    private func captureRegion(_ rect: CGRect) async throws -> Screenshot {
        let (display, windows) = try await provider.display(for: rect)
        let scale = display.backingScaleFactor

        // Capture the full display, then crop — this sidesteps SCK's sourceRect
        // coordinate space ambiguity. Optimise to sourceRect in a later phase.
        let fullImage = try await streamCapture(display: display, windows: windows)
        let cropped = try crop(image: fullImage, rect: rect, display: display, scale: scale)
        return Screenshot(image: cropped, sourceRect: rect, scaleFactor: scale)
    }

    // MARK: - Window

    private func captureWindow(windowID: CGWindowID) async throws -> Screenshot {
        let window = try await provider.window(withID: windowID)
        let frame = window.appKitFrame
        // Use the scale of the display the window is (mostly) on, so a window on a
        // 1x external monitor is not captured at 2x and vice versa.
        let scale = ScreenGeometry.screen(containing: frame)?.backingScaleFactor ?? 2.0

        let filter = SCContentFilter(desktopIndependentWindow: window)
        let config = baseConfig()
        config.width = Int(window.frame.width * scale)
        config.height = Int(window.frame.height * scale)

        let image = try await windowImage(filter: filter, config: config)
        return Screenshot(image: image, sourceRect: frame, scaleFactor: scale)
    }

    /// One picture of a window.
    ///
    /// A stream of a window that stands still may never deliver a complete frame,
    /// and the capture then times out. The screenshot API has no such wait.
    private func windowImage(filter: SCContentFilter, config: SCStreamConfiguration) async throws -> CGImage {
        guard #available(macOS 14, *) else {
            return try await singleFrameCapture(filter: filter, config: config)
        }
        // The size asked for is that of the window alone.
        config.ignoreShadowsSingleWindow = true
        let request = UncheckedBox(value: (filter: filter, config: config))
        return try await withTimeout(seconds: 5) {
            try await SCScreenshotManager.captureImage(
                contentFilter: request.value.filter, configuration: request.value.config)
        }
    }

    // MARK: - Full screen

    private func captureFullScreen(displayID: CGDirectDisplayID) async throws -> Screenshot {
        let (display, windows) = try await provider.display(withID: displayID)
        return try await capture(display: display, windows: windows)
    }

    /// Captures a display the caller has already resolved.
    ///
    /// The overlay and window-picker flows list every display up front, so they
    /// come through here: re-resolving each one by ID would repeat the
    /// `SCShareableContent` query once per display for content already in hand.
    ///
    /// `windows` are the windows on screen, from the same query; Reticle's own
    /// floating ones among them are left out of the picture.
    public func capture(display: SCDisplay, windows: [SCWindow]) async throws -> Screenshot {
        let scale = display.backingScaleFactor
        let image = try await streamCapture(display: display, windows: windows)
        return Screenshot(image: image, sourceRect: display.appKitFrame, scaleFactor: scale)
    }

    /// Captures one frozen frame per display, with the streams running concurrently.
    ///
    /// Stream setup is what a capture actually spends its time on:
    /// `startCapture()` negotiates with the window server, and the first
    /// complete frame only follows once that is done.  Taken one display at a
    /// time, a three-monitor overlay paid that cost three times over before
    /// anything appeared on screen — and the overlay cannot be shown until the
    /// last display's background is in hand, so the whole wait is visible as
    /// lag between the hotkey and the dimmed screen.
    ///
    /// The actor is reentrant, so the per-display calls release it at each
    /// suspension point and their setups overlap; the wait becomes roughly that
    /// of the slowest single display instead of the sum of all of them.  Peak
    /// memory is unchanged, because the caller holds every frame at once anyway.
    ///
    /// Results come back in the order of `displays`, not the order they finished.
    public func capture(displays: [SCDisplay], windows: [SCWindow]) async throws -> [Screenshot] {
        // One display is the common case and a task group would only add
        // scheduling to it.
        guard displays.count > 1 else {
            guard let display = displays.first else { return [] }
            let shot = try await capture(display: display, windows: windows)
            return [shot]
        }

        let boxed = UncheckedBox(value: (displays: displays, windows: windows))
        var collected = [Screenshot?](repeating: nil, count: displays.count)

        try await withThrowingTaskGroup(of: (Int, Screenshot).self) { group in
            for index in displays.indices {
                group.addTask { [self] in
                    let shot = try await capture(display: boxed.value.displays[index], windows: boxed.value.windows)
                    return (index, shot)
                }
            }
            for try await (index, shot) in group {
                collected[index] = shot
            }
        }

        return collected.compactMap { $0 }
    }

    // MARK: - SCStream helpers

    private func streamCapture(display: SCDisplay, windows: [SCWindow]) async throws -> CGImage {
        let filter = await SCContentFilter.display(display, from: windows)
        let config = baseConfig()
        // SCDisplay.width/height are in points. Asking SCK for that many pixels gives a
        // half-resolution image on Retina displays, so request the backing pixel size.
        let scale = display.backingScaleFactor
        config.width = Int((CGFloat(display.width) * scale).rounded())
        config.height = Int((CGFloat(display.height) * scale).rounded())
        return try await singleFrameCapture(filter: filter, config: config)
    }

    /// Starts an `SCStream`, waits for the first complete frame (5 s timeout), stops the stream.
    private func singleFrameCapture(
        filter: SCContentFilter,
        config: SCStreamConfiguration
    ) async throws -> CGImage {
        let frameCapture = FrameCapture()
        let stream = SCStream(filter: filter, configuration: config, delegate: frameCapture)
        try stream.addStreamOutput(
            frameCapture,
            type: .screen,
            sampleHandlerQueue: .global(qos: .userInitiated)
        )
        try await stream.startCapture()

        do {
            // Race the frame against a 5-second timeout.
            let buffer = try await withTimeout(seconds: 5) {
                try await frameCapture.waitForFrame()
            }
            try await stream.stopCapture()
            return try ImageConverter.cgImage(from: buffer)
        } catch {
            try? await stream.stopCapture()
            throw error
        }
    }

    private func baseConfig() -> SCStreamConfiguration {
        let config = SCStreamConfiguration()
        // Full color for every pixel. Left unset, frames arrive with their color
        // at a lower resolution, and it bleeds across sharp edges and small text.
        config.pixelFormat = kCVPixelFormatType_32BGRA
        config.showsCursor = false
        config.minimumFrameInterval = CMTime(value: 1, timescale: 60)
        config.queueDepth = 3
        return config
    }

    // MARK: - Crop

    /// Crops a full-display CGImage to the requested screen rect.
    ///
    /// Coordinate spaces:
    /// - `rect` and `display.appKitFrame` use AppKit screen coords: origin bottom-left, points.
    /// - `CGImage` origin is top-left, pixels.
    private func crop(
        image: CGImage,
        rect: CGRect,
        display: SCDisplay,
        scale: CGFloat
    ) throws -> CGImage {
        // `display.frame` is Quartz space; `rect` is AppKit space. Use the AppKit frame
        // so the subtraction below is between rects in the same space.
        let displayFrame = display.appKitFrame

        // Translate rect into display-local coordinates (still bottom-left origin).
        let localX = rect.minX - displayFrame.minX
        let localY = rect.minY - displayFrame.minY

        // Flip Y to match CGImage's top-left origin.
        let flippedY = displayFrame.height - localY - rect.height

        // Map points → pixels with the image's real ratio rather than the nominal
        // backing scale, so "More Space"-style scaled modes still crop exactly.
        let sx = displayFrame.width > 0 ? CGFloat(image.width) / displayFrame.width : scale
        let sy = displayFrame.height > 0 ? CGFloat(image.height) / displayFrame.height : scale
        let pixelRect = CGRect(
            x: localX * sx,
            y: flippedY * sy,
            width: rect.width * sx,
            height: rect.height * sy
        ).integral
        guard let cropped = image.cropping(to: pixelRect) else {
            throw CaptureError.invalidFrame
        }
        return cropped
    }
}

// MARK: - Sendable bridging

/// Carries a non-`Sendable` ScreenCaptureKit value into a child task.
///
/// `SCDisplay` is a read-only description of a connected display — an ID, a
/// frame and a pixel size — and ScreenCaptureKit hands out the same instances
/// to every caller.  Nothing here mutates one; each child task only reads it to
/// build its own `SCContentFilter`.
private struct UncheckedBox<Value>: @unchecked Sendable {
    let value: Value
}

// MARK: - Timeout helper

/// Races `operation` against a deadline; throws `CaptureError.timeout` if the
/// deadline fires first.
///
/// `T` is intentionally unconstrained — `CMSampleBuffer` is `@_nonSendable` in the SDK
/// but safe here because we consume the buffer on the same task before it escapes.
private func withTimeout<T>(
    seconds: Double,
    operation: @escaping () async throws -> T
) async throws -> T {
    try await withThrowingTaskGroup(of: T.self) { group in
        group.addTask { try await operation() }
        group.addTask {
            try await Task.sleep(nanoseconds: UInt64(seconds * 1_000_000_000))
            throw CaptureError.timeout
        }
        guard let result = try await group.next() else {
            group.cancelAll()
            throw CaptureError.timeout
        }
        group.cancelAll()
        return result
    }
}
