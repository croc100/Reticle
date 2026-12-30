import CoreGraphics
import Defaults
import ReticleCore
import ReticlePipeline
import ReticleTools
import SwiftUI

/// The backdrops offered by Beautify.
enum BeautifyBackdrop: String, CaseIterable, Defaults.Serializable {
    case violet, ocean, sunset, forest, white, dark, none

    var title: String { self == .none ? "Transparent" : rawValue.capitalized }

    var background: ImageBeautifier.Background {
        switch self {
        case .violet: return .gradient(.init(hex: 0x6A5AF9), .init(hex: 0xF857A6))
        case .ocean: return .gradient(.init(hex: 0x2193B0), .init(hex: 0x6DD5ED))
        case .sunset: return .gradient(.init(hex: 0xFF512F), .init(hex: 0xF9D423))
        case .forest: return .gradient(.init(hex: 0x134E5E), .init(hex: 0x71B280))
        case .white: return .solid(.init(hex: 0xFFFFFF))
        case .dark: return .solid(.init(hex: 0x1E1E22))
        case .none: return .transparent
        }
    }
}

/// One look, shared by the Beautify window and the after-capture step.
extension Defaults.Keys {
    static let beautifyPadding = Key<Double>("beautifyPadding", default: 48)
    static let beautifyCorners = Key<Double>("beautifyCorners", default: 12)
    static let beautifyShadow = Key<Double>("beautifyShadow", default: 24)
    static let beautifyBackdrop = Key<BeautifyBackdrop>("beautifyBackdrop", default: .violet)
}

extension ImageBeautifier.Style {
    static var stored: Self {
        Self(padding: Defaults[.beautifyPadding], cornerRadius: Defaults[.beautifyCorners],
             shadow: Defaults[.beautifyShadow], background: Defaults[.beautifyBackdrop].background)
    }
}

/// After-capture task that puts the capture on the chosen backdrop.
struct BeautifyTask: AfterCaptureTask {
    func execute(screenshot: inout Screenshot, context: CaptureContext) async throws {
        let style = ImageBeautifier.Style.stored
        let image = try ImageBeautifier.render(
            screenshot.image, style: style, scale: Double(screenshot.scaleFactor))
        screenshot = Screenshot(
            image: image,
            capturedAt: screenshot.capturedAt,
            sourceRect: screenshot.sourceRect.insetBy(dx: -style.padding, dy: -style.padding),
            scaleFactor: screenshot.scaleFactor)
    }
}

/// The sliders and the backdrop menu.
struct BeautifyControls: View {
    @Default(.beautifyPadding) private var padding
    @Default(.beautifyCorners) private var corners
    @Default(.beautifyShadow) private var shadow
    @Default(.beautifyBackdrop) private var backdrop

    var body: some View {
        HStack(spacing: 16) {
            slider("Padding", $padding, 0...200)
            slider("Corners", $corners, 0...60)
            slider("Shadow", $shadow, 0...80)
            Picker("Background", selection: $backdrop) {
                ForEach(BeautifyBackdrop.allCases, id: \.self) { Text($0.title).tag($0) }
            }
            .fixedSize()
        }
    }

    private func slider(_ title: String, _ value: Binding<Double>, _ range: ClosedRange<Double>) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title).font(.caption).foregroundStyle(.secondary)
            Slider(value: value, in: range)
        }
    }
}
