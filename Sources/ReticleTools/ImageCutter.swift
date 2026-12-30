import CoreGraphics

/// Takes a strip out of an image and joins what is left.
public enum ImageCutter {

    /// - Parameters:
    ///   - axis: `vertical` removes rows, making the image shorter;
    ///     `horizontal` removes columns, making it narrower.
    ///   - range: the pixels to remove, counted from the top or the left.
    public static func cut(_ image: CGImage, axis: ImageCombiner.Axis, range: Range<Int>) throws -> CGImage {
        let length = axis == .vertical ? image.height : image.width
        let strip = range.clamped(to: 0..<length)
        guard !strip.isEmpty else { throw ToolError.nothingToDo("Drag over the part to remove.") }
        guard strip.count < length else { throw ToolError.nothingToDo("That would remove the whole image.") }

        let parts = [0..<strip.lowerBound, strip.upperBound..<length].filter { !$0.isEmpty }.map { part in
            axis == .vertical
                ? CGRect(x: 0, y: part.lowerBound, width: image.width, height: part.count)
                : CGRect(x: part.lowerBound, y: 0, width: part.count, height: image.height)
        }
        return try ImageCombiner.combine(try parts.map { rect in
            guard let piece = image.cropping(to: rect) else { throw ToolError.tooLarge }
            return piece
        }, axis: axis)
    }
}
