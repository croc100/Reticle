import CoreGraphics

/// Puts an image on a backdrop with padding, round corners and a shadow.
public enum ImageBeautifier {

    public struct Color: Sendable, Equatable {
        public var red: Double
        public var green: Double
        public var blue: Double

        public init(_ red: Double, _ green: Double, _ blue: Double) {
            self.red = red
            self.green = green
            self.blue = blue
        }

        /// From `0xRRGGBB`.
        public init(hex: UInt32) {
            self.init(
                Double((hex >> 16) & 0xFF) / 255,
                Double((hex >> 8) & 0xFF) / 255,
                Double(hex & 0xFF) / 255)
        }

        var cgColor: CGColor { CGColor(srgbRed: red, green: green, blue: blue, alpha: 1) }
    }

    public enum Background: Sendable, Equatable {
        case transparent
        case solid(Color)
        /// Runs from the top left corner to the bottom right one.
        case gradient(Color, Color)
    }

    /// Lengths are in points of the source image; `scale` turns them into pixels.
    public struct Style: Sendable, Equatable {
        public var padding: Double
        public var cornerRadius: Double
        public var shadow: Double
        public var background: Background

        public init(
            padding: Double = 48, cornerRadius: Double = 12, shadow: Double = 24,
            background: Background = .gradient(Color(hex: 0x6A5AF9), Color(hex: 0xF857A6))
        ) {
            self.padding = padding
            self.cornerRadius = cornerRadius
            self.shadow = shadow
            self.background = background
        }
    }

    public static func render(_ image: CGImage, style: Style, scale: Double = 1) throws -> CGImage {
        let pad = Int((max(0, style.padding) * scale).rounded())
        let width = image.width + pad * 2
        let height = image.height + pad * 2
        let context = try ImageFile.canvas(width: width, height: height)
        let canvas = CGRect(x: 0, y: 0, width: width, height: height)
        fill(canvas, with: style.background, in: context)

        let frame = CGRect(x: pad, y: pad, width: image.width, height: image.height)
        let limit = min(frame.width, frame.height) / 2
        let radius = min(max(0, style.cornerRadius * scale), limit)
        let shape = CGPath(roundedRect: frame, cornerWidth: radius, cornerHeight: radius, transform: nil)

        if style.shadow > 0 {
            context.saveGState()
            // Only outside the picture, so a see-through image does not turn black.
            context.addRect(canvas)
            context.addPath(shape)
            context.clip(using: .evenOdd)
            context.setShadow(
                offset: CGSize(width: 0, height: -style.shadow * scale / 3),
                blur: style.shadow * scale,
                color: CGColor(srgbRed: 0, green: 0, blue: 0, alpha: 0.5))
            context.setFillColor(CGColor(srgbRed: 0, green: 0, blue: 0, alpha: 1))
            context.addPath(shape)
            context.fillPath()
            context.restoreGState()
        }

        context.saveGState()
        context.addPath(shape)
        context.clip()
        context.draw(image, in: frame)
        context.restoreGState()

        guard let result = context.makeImage() else { throw ToolError.tooLarge }
        return result
    }

    private static func fill(_ rect: CGRect, with background: Background, in context: CGContext) {
        switch background {
        case .transparent:
            break
        case .solid(let color):
            context.setFillColor(color.cgColor)
            context.fill(rect)
        case .gradient(let from, let to):
            guard let gradient = CGGradient(
                colorsSpace: CGColorSpace(name: CGColorSpace.sRGB),
                colors: [from.cgColor, to.cgColor] as CFArray, locations: [0, 1]) else { return }
            context.drawLinearGradient(
                gradient,
                start: CGPoint(x: rect.minX, y: rect.maxY),
                end: CGPoint(x: rect.maxX, y: rect.minY),
                options: [])
        }
    }
}
