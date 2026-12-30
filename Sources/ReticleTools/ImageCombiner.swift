import CoreGraphics

/// Joins images side by side or on top of each other.
public enum ImageCombiner {

    public enum Axis: String, CaseIterable, Sendable { case vertical, horizontal }

    /// Where a smaller image sits across the joining direction.
    /// `start` is the left edge when stacking and the top edge when side by side.
    public enum Alignment: String, CaseIterable, Sendable { case start, center, end }

    public static func combine(
        _ images: [CGImage],
        axis: Axis,
        alignment: Alignment = .start,
        spacing: Int = 0
    ) throws -> CGImage {
        guard !images.isEmpty else { throw ToolError.nothingToDo("Add at least one image.") }
        let gap = max(0, spacing)
        let gaps = gap * (images.count - 1)
        let widths = images.map(\.width)
        let heights = images.map(\.height)
        let width = axis == .horizontal ? widths.reduce(gaps, +) : widths.max() ?? 0
        let height = axis == .vertical ? heights.reduce(gaps, +) : heights.max() ?? 0

        let context = try ImageFile.canvas(width: width, height: height)
        var offset = 0
        for image in images {
            let left: Int
            let top: Int
            switch axis {
            case .vertical:
                left = inset(alignment, free: width - image.width)
                top = offset
                offset += image.height + gap
            case .horizontal:
                left = offset
                top = inset(alignment, free: height - image.height)
                offset += image.width + gap
            }
            // The context counts from the bottom.
            context.draw(image, in: CGRect(
                x: left, y: height - top - image.height,
                width: image.width, height: image.height))
        }
        guard let result = context.makeImage() else { throw ToolError.tooLarge }
        return result
    }

    private static func inset(_ alignment: Alignment, free: Int) -> Int {
        switch alignment {
        case .start: return 0
        case .center: return free / 2
        case .end: return free
        }
    }
}
