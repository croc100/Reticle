import AppKit
import ScreenCaptureKit
import Foundation

/// Fetches the list of available displays and on-screen windows from ScreenCaptureKit.
///
/// Every method here is a fresh `SCShareableContent` query, which enumerates the
/// whole desktop and is the slowest step in a capture — not something to repeat
/// in a loop.  Fetch once with ``fetchContent()`` and pass the resulting
/// `SCDisplay`/`SCWindow` values on, rather than re-resolving them by ID.
public actor DisplayProvider {
    public init() {}

    /// Returns all connected displays and all currently on-screen windows.
    public func fetchContent() async throws -> (displays: [SCDisplay], windows: [SCWindow]) {
        do {
            let content = try await SCShareableContent.excludingDesktopWindows(
                false,
                onScreenWindowsOnly: true
            )
            return (content.displays, content.windows)
        } catch {
            throw CaptureError.permissionDenied
        }
    }

    /// Returns the display whose frame has the largest intersection with `rect`.
    /// Falls back to the primary display if no intersection is found.
    ///
    /// `rect` is in AppKit coordinates (bottom-left origin), like every rect Reticle
    /// stores, so it is compared against `appKitFrame`, not the Quartz-space `frame`.
    ///
    /// Comes with the windows on screen, which the same query already returned.
    func display(for rect: CGRect) async throws -> (display: SCDisplay, windows: [SCWindow]) {
        let (displays, windows) = try await fetchContent()
        guard !displays.isEmpty else { throw CaptureError.noMatchingContent }
        let best = displays.max { a, b in
            a.appKitFrame.intersection(rect).area < b.appKitFrame.intersection(rect).area
        }
        return (best ?? displays[0], windows)
    }

    /// Returns the `SCWindow` matching the given `CGWindowID`, if it is currently on screen.
    public func window(withID windowID: CGWindowID) async throws -> SCWindow {
        let (_, windows) = try await fetchContent()
        guard let window = windows.first(where: { $0.windowID == windowID }) else {
            throw CaptureError.noMatchingContent
        }
        return window
    }

    /// Returns the display matching `displayID`, or the primary display as fallback.
    func display(withID displayID: CGDirectDisplayID) async throws -> (display: SCDisplay, windows: [SCWindow]) {
        let (displays, windows) = try await fetchContent()
        guard !displays.isEmpty else { throw CaptureError.noMatchingContent }
        return (displays.first(where: { $0.displayID == displayID }) ?? displays[0], windows)
    }
}

// MARK: - Helpers

public extension SCDisplay {
    /// The backing scale factor (1.0 or 2.0) by correlating displayID with NSScreen.
    var backingScaleFactor: CGFloat {
        ScreenGeometry.screen(for: displayID)?.backingScaleFactor ?? 2.0
    }
}

private extension CGRect {
    var area: CGFloat { isNull ? 0 : width * height }
}
