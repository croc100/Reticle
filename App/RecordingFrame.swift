import AppKit
import QuartzCore
import ReticleCapture

/// A dashed border around the area being recorded, which is not in the recording.
@MainActor
final class RecordingFrame {

    private static let width: CGFloat = 3
    private let window: NSWindow

    /// - Parameter rect: The recorded area, in AppKit screen coordinates.
    init(around rect: CGRect) {
        // Outside the area, so the border covers nothing that is recorded.
        let frame = rect.insetBy(dx: -Self.width, dy: -Self.width)
        window = NSWindow(contentRect: frame, styleMask: .borderless, backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.isOpaque = false
        window.backgroundColor = .clear
        window.hasShadow = false
        window.level = .floating
        window.ignoresMouseEvents = true
        window.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary]

        let border = CAShapeLayer()
        border.path = CGPath(rect: CGRect(origin: .zero, size: frame.size)
            .insetBy(dx: Self.width / 2, dy: Self.width / 2), transform: nil)
        border.fillColor = nil
        border.strokeColor = NSColor.systemRed.cgColor
        border.lineWidth = Self.width
        border.lineDashPattern = [8, 5]
        let view = NSView(frame: CGRect(origin: .zero, size: frame.size))
        view.wantsLayer = true
        view.layer?.addSublayer(border)
        window.contentView = view
        window.setFrame(frame, display: true)

        HiddenWindows.add(window)
        window.orderFrontRegardless()
        // On screen before the recorder lists the windows to leave out.
        CATransaction.flush()
    }

    func close() { window.orderOut(nil) }
}
