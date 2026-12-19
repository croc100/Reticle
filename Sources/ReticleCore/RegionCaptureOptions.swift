import Defaults
import Foundation

// MARK: - Region capture options (ShareX "Region capture" settings)

/// Look-and-feel options for the region-selection overlay.
///
/// Mirrors the options ShareX exposes under Task settings → Region capture,
/// so someone coming from ShareX can make the overlay feel the same.
public struct RegionCaptureOptions: Sendable, Equatable {
    /// Black overlay alpha over the frozen screen, 0 … 0.9.
    public var dimStrength: Double
    /// Thin full-screen crosshair lines through the cursor.
    public var showScreenCrosshair: Bool
    /// Pixel loupe next to the cursor.
    public var showMagnifier: Bool
    /// Square loupe instead of a round one.
    public var squareMagnifier: Bool
    /// Source pixels per side shown in the loupe (odd number, 5 … 31).
    public var magnifierPixelCount: Int
    /// On-screen points per source pixel in the loupe (3 … 20).
    public var magnifierPixelSize: Int
    /// Position / size / colour readout next to the cursor and selection.
    public var showInfo: Bool
    /// Highlight the window under the cursor; one click captures it.
    public var detectWindows: Bool
    /// Animated dashed ("marching ants") selection border.
    public var animatedBorder: Bool

    public init(
        dimStrength: Double,
        showScreenCrosshair: Bool,
        showMagnifier: Bool,
        squareMagnifier: Bool,
        magnifierPixelCount: Int,
        magnifierPixelSize: Int,
        showInfo: Bool,
        detectWindows: Bool,
        animatedBorder: Bool
    ) {
        self.dimStrength = dimStrength
        self.showScreenCrosshair = showScreenCrosshair
        self.showMagnifier = showMagnifier
        self.squareMagnifier = squareMagnifier
        self.magnifierPixelCount = magnifierPixelCount
        self.magnifierPixelSize = magnifierPixelSize
        self.showInfo = showInfo
        self.detectWindows = detectWindows
        self.animatedBorder = animatedBorder
    }

    /// The values a fresh ShareX install uses.
    public static let shareXDefaults = RegionCaptureOptions(
        dimStrength: 0.10,
        showScreenCrosshair: false,
        showMagnifier: true,
        squareMagnifier: false,
        magnifierPixelCount: 15,
        magnifierPixelSize: 10,
        showInfo: true,
        detectWindows: true,
        animatedBorder: true
    )

    /// Current values from user defaults, clamped to safe ranges.
    public static var current: RegionCaptureOptions {
        var count = min(31, max(5, Defaults[.regionMagnifierPixelCount]))
        if count.isMultiple(of: 2) { count += 1 }   // the centre pixel needs an odd grid
        return RegionCaptureOptions(
            dimStrength: min(0.9, max(0, Defaults[.regionDimStrength])),
            showScreenCrosshair: Defaults[.regionShowScreenCrosshair],
            showMagnifier: Defaults[.regionShowMagnifier],
            squareMagnifier: Defaults[.regionSquareMagnifier],
            magnifierPixelCount: count,
            magnifierPixelSize: min(20, max(3, Defaults[.regionMagnifierPixelSize])),
            showInfo: Defaults[.regionShowInfo],
            detectWindows: Defaults[.regionDetectWindows],
            animatedBorder: Defaults[.regionAnimatedBorder]
        )
    }

    /// Writes every value back to the ShareX defaults.
    public static func resetToShareXDefaults() {
        let defaults = shareXDefaults
        Defaults[.regionDimStrength] = defaults.dimStrength
        Defaults[.regionShowScreenCrosshair] = defaults.showScreenCrosshair
        Defaults[.regionShowMagnifier] = defaults.showMagnifier
        Defaults[.regionSquareMagnifier] = defaults.squareMagnifier
        Defaults[.regionMagnifierPixelCount] = defaults.magnifierPixelCount
        Defaults[.regionMagnifierPixelSize] = defaults.magnifierPixelSize
        Defaults[.regionShowInfo] = defaults.showInfo
        Defaults[.regionDetectWindows] = defaults.detectWindows
        Defaults[.regionAnimatedBorder] = defaults.animatedBorder
    }
}

public extension Defaults.Keys {
    static let regionDimStrength = Key<Double>(
        "regionDimStrength", default: RegionCaptureOptions.shareXDefaults.dimStrength)
    static let regionShowScreenCrosshair = Key<Bool>(
        "regionShowScreenCrosshair", default: RegionCaptureOptions.shareXDefaults.showScreenCrosshair)
    static let regionShowMagnifier = Key<Bool>(
        "regionShowMagnifier", default: RegionCaptureOptions.shareXDefaults.showMagnifier)
    static let regionSquareMagnifier = Key<Bool>(
        "regionSquareMagnifier", default: RegionCaptureOptions.shareXDefaults.squareMagnifier)
    static let regionMagnifierPixelCount = Key<Int>(
        "regionMagnifierPixelCount", default: RegionCaptureOptions.shareXDefaults.magnifierPixelCount)
    static let regionMagnifierPixelSize = Key<Int>(
        "regionMagnifierPixelSize", default: RegionCaptureOptions.shareXDefaults.magnifierPixelSize)
    static let regionShowInfo = Key<Bool>(
        "regionShowInfo", default: RegionCaptureOptions.shareXDefaults.showInfo)
    static let regionDetectWindows = Key<Bool>(
        "regionDetectWindows", default: RegionCaptureOptions.shareXDefaults.detectWindows)
    static let regionAnimatedBorder = Key<Bool>(
        "regionAnimatedBorder", default: RegionCaptureOptions.shareXDefaults.animatedBorder)
}
