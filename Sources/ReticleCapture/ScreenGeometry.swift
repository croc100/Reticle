import AppKit
import CoreGraphics
import ScreenCaptureKit

/// Converts between the two global coordinate spaces macOS uses.
///
/// - Quartz / ScreenCaptureKit (`SCDisplay.frame`, `SCWindow.frame`, `CGWindowList`):
///   origin at the top-left of the primary display, y grows downward.
/// - AppKit (`NSScreen.frame`, `NSWindow.frame`, `NSEvent.mouseLocation`):
///   origin at the bottom-left of the primary display, y grows upward.
///
/// Everything inside Reticle (overlay windows, stored regions, `Screenshot.sourceRect`)
/// is AppKit; SCK geometry has to be converted on the way in.
///
/// Like `SCDisplay.backingScaleFactor`, these read `NSScreen` directly so the
/// `Capturer` actor can use them without hopping to the main actor.
public enum ScreenGeometry {
    /// Height of the primary display (the one with the menu bar), which anchors both spaces.
    public static var primaryHeight: CGFloat {
        NSScreen.screens.first?.frame.height ?? CGDisplayBounds(CGMainDisplayID()).height
    }

    /// Converts a Quartz-space rect to AppKit space (the flip is its own inverse).
    public static func appKitRect(fromQuartz rect: CGRect, primaryHeight: CGFloat) -> CGRect {
        CGRect(x: rect.minX, y: primaryHeight - rect.maxY, width: rect.width, height: rect.height)
    }

    /// Converts a Quartz-space rect to AppKit space using the live primary display height.
    public static func appKitRect(fromQuartz rect: CGRect) -> CGRect {
        appKitRect(fromQuartz: rect, primaryHeight: primaryHeight)
    }

    /// Converts an AppKit-space rect to Quartz space.
    public static func quartzRect(fromAppKit rect: CGRect) -> CGRect {
        appKitRect(fromQuartz: rect, primaryHeight: primaryHeight)
    }

    /// The `NSScreen` with the largest overlap with an AppKit-space rect.
    public static func screen(containing rect: CGRect) -> NSScreen? {
        NSScreen.screens.max {
            $0.frame.intersection(rect).area < $1.frame.intersection(rect).area
        }
    }

    /// The `NSScreen` for a CoreGraphics display ID.
    public static func screen(for displayID: CGDirectDisplayID) -> NSScreen? {
        NSScreen.screens.first {
            ($0.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? CGDirectDisplayID) == displayID
        }
    }
}

public extension SCDisplay {
    /// The display's frame in AppKit coordinates (bottom-left origin, points).
    ///
    /// Taken from the matching `NSScreen` when there is one, so it is exactly the frame
    /// an overlay window must use to cover this display.
    var appKitFrame: CGRect {
        ScreenGeometry.screen(for: displayID)?.frame
            ?? ScreenGeometry.appKitRect(fromQuartz: frame)
    }
}

public extension SCWindow {
    /// The window's frame in AppKit coordinates (bottom-left origin, points).
    var appKitFrame: CGRect {
        ScreenGeometry.appKitRect(fromQuartz: frame)
    }
}

private extension CGRect {
    var area: CGFloat { isNull ? 0 : width * height }
}
