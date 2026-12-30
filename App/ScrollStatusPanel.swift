import AppKit
import ReticleCapture
import SwiftUI

// MARK: - ScrollStatusPanel

/// Says that a scroll capture is running, and notices when Esc asks it to stop.
@MainActor
final class ScrollStatusPanel {

    private(set) var isStopped = false

    private let panel: NSPanel
    private var monitors: [Any] = []

    /// - Parameter frame: The window being captured, in AppKit coordinates.
    init(above frame: CGRect) {
        let view = NSHostingView(rootView: ScrollStatusView())
        panel = NSPanel(contentRect: NSRect(origin: .zero, size: view.fittingSize),
                        styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        panel.contentView = view
        panel.level = .popUpMenu
        panel.backgroundColor = .clear
        panel.isOpaque = false
        panel.isReleasedWhenClosed = false
        panel.hidesOnDeactivate = false
        // The scrolling has to reach the window underneath.
        panel.ignoresMouseEvents = true
        HiddenWindows.add(panel)

        let visible = (ScreenGeometry.screen(containing: frame) ?? NSScreen.main)?.visibleFrame ?? frame
        panel.setFrameOrigin(NSPoint(x: visible.midX - view.fittingSize.width / 2,
                                     y: visible.maxY - view.fittingSize.height - 12))
        panel.orderFrontRegardless()

        // The captured app is in front, so the key goes there and not to Reticle.
        let global = NSEvent.addGlobalMonitorForEvents(matching: .keyDown) { [weak self] event in
            guard event.keyCode == 53 else { return }
            MainActor.assumeIsolated { self?.isStopped = true }
        }
        let local = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            guard event.keyCode == 53 else { return event }
            MainActor.assumeIsolated { self?.isStopped = true }
            return nil
        }
        monitors = [global, local].compactMap { $0 }
    }

    func close() {
        monitors.forEach(NSEvent.removeMonitor)
        monitors = []
        panel.orderOut(nil)
    }
}

private struct ScrollStatusView: View {
    var body: some View {
        HStack(spacing: 8) {
            ProgressView().controlSize(.small)
            Text("Capturing. Press Esc to stop and keep what is there.")
                .font(.system(size: 13))
        }
        .fixedSize()
        .padding(.horizontal, 14)
        .padding(.vertical, 9)
        .background(.regularMaterial, in: Capsule())
    }
}
