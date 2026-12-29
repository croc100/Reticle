import CoreGraphics

extension CGImage {
    /// Crops to a rect measured from the bottom left, the way drawing into a
    /// `CGContext` is.
    ///
    /// `cropping(to:)` counts from the top row instead.  Handing it a bottom-left
    /// rect returned the vertical mirror image of the area asked for.
    func cropping(toBottomLeft rect: CGRect) -> CGImage? {
        cropping(to: CGRect(x: rect.minX, y: CGFloat(height) - rect.maxY,
                            width: rect.width, height: rect.height))
    }
}
