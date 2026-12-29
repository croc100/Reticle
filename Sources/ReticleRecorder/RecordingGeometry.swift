import CoreGraphics
import Foundation

/// What a recording asks ScreenCaptureKit for: which part of the display, and
/// how many pixels to deliver it in.
struct RecordingGeometry: Equatable {
    /// Part of the display to record, in display-local points with a top-left
    /// origin.  Nil records the whole display.
    let sourceRect: CGRect?
    let width: Int
    let height: Int

    /// Works out the geometry, or returns nil when nothing recordable is left.
    ///
    /// - Parameters:
    ///   - captureRect: requested area in AppKit screen coordinates, like every
    ///     rect Reticle stores.  Clipped to the display.
    ///   - displayFrame: the display's frame in the same space.
    ///   - scale: backing pixels per point, so Retina recordings are sharp.
    ///   - limits: the largest frame the output format can take.
    init?(captureRect: CGRect?, displayFrame: CGRect, scale: CGFloat, limits: Limits) {
        let area: CGRect
        if let captureRect {
            let clipped = captureRect.intersection(displayFrame)
            guard !clipped.isNull, !clipped.isEmpty else { return nil }
            area = clipped
            // AppKit measures up from the bottom, ScreenCaptureKit down from the top.
            sourceRect = CGRect(x: clipped.minX - displayFrame.minX,
                                y: displayFrame.maxY - clipped.maxY,
                                width: clipped.width,
                                height: clipped.height)
        } else {
            area = displayFrame
            sourceRect = nil
        }

        let pixelWidth = area.width * scale
        let pixelHeight = area.height * scale
        guard pixelWidth > 0, pixelHeight > 0 else { return nil }
        let shrink = min(1,
                         limits.longestSide / max(pixelWidth, pixelHeight),
                         (limits.pixels / (pixelWidth * pixelHeight)).squareRoot())

        // H.264 needs even dimensions.
        width = Int((pixelWidth * shrink).rounded()) & ~1
        height = Int((pixelHeight * shrink).rounded()) & ~1
        guard width > 0, height > 0 else { return nil }
    }

    struct Limits {
        let longestSide: CGFloat
        let pixels: CGFloat

        /// What H.264 level 5.1 allows, which every hardware encoder supports.
        /// A 5K or 6K display is scaled down to it rather than failing.
        static let mp4 = Limits(longestSide: 4096, pixels: 4096 * 2304)
        /// Larger GIFs are impractical to share and gain little from it.
        static let gif = Limits(longestSide: 1280, pixels: 1280 * 1280)
    }
}
