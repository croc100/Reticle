import CoreGraphics

/// Cuts an image into a grid.
public enum ImageSplitter {

    /// The pieces row by row from the top left. Pixels that do not divide evenly
    /// are spread over the pieces, so none are lost.
    public static func split(_ image: CGImage, columns: Int, rows: Int) throws -> [CGImage] {
        guard columns > 0, rows > 0, columns * rows > 1 else {
            throw ToolError.nothingToDo("Choose at least two pieces.")
        }
        guard columns <= image.width, rows <= image.height else {
            throw ToolError.nothingToDo("The image is too small for that many pieces.")
        }
        var pieces: [CGImage] = []
        for row in 0..<rows {
            for column in 0..<columns {
                let left = image.width * column / columns
                let right = image.width * (column + 1) / columns
                let top = image.height * row / rows
                let bottom = image.height * (row + 1) / rows
                // `cropping(to:)` counts rows from the top.
                guard let piece = image.cropping(to: CGRect(
                    x: left, y: top, width: right - left, height: bottom - top))
                else { throw ToolError.tooLarge }
                pieces.append(piece)
            }
        }
        return pieces
    }
}
