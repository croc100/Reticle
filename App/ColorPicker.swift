import AppKit

/// Picks a colour anywhere on screen and copies it as HEX.
///
/// Uses the system eyedropper.  The loupe this replaced was drawn by Reticle in
/// a panel that could not become key, so Escape never reached it, and the click
/// that picked a colour also pressed whatever was under the pointer.
@MainActor
enum ColorPicker {

    /// Kept while the eyedropper is up, and used to ignore a second request.
    private static var sampler: NSColorSampler?

    static func pick() {
        guard sampler == nil else { return }
        let current = NSColorSampler()
        sampler = current
        current.show { color in
            MainActor.assumeIsolated {
                sampler = nil
                guard let color, let hex = hexString(color) else { return }
                NSPasteboard.general.clearContents()
                NSPasteboard.general.setString(hex, forType: .string)
                Task { await UploadService.postNotification(title: "Color copied", body: hex) }
            }
        }
    }

    static func hexString(_ color: NSColor) -> String? {
        guard let rgb = color.usingColorSpace(.sRGB) else { return nil }
        let parts = [rgb.redComponent, rgb.greenComponent, rgb.blueComponent].map {
            Int((min(max($0, 0), 1) * 255).rounded())
        }
        return String(format: "#%02X%02X%02X", parts[0], parts[1], parts[2])
    }
}
