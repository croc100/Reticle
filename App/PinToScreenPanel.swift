import AppKit

/// Creates a floating, always-on-top window showing a captured image.
/// Multiple images can be pinned simultaneously — each call creates a new panel.
@MainActor
final class PinToScreenPanel: NSObject, NSWindowDelegate {

    // Retains all live pinned panels to prevent deallocation.
    private static var active: [PinToScreenPanel] = []

    static func pin(image: CGImage) {
        let p = PinToScreenPanel(image: image)
        active.append(p)
        p.panel.center()
        p.panel.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
    }

    // MARK: -

    private var panel: NSPanel!

    private init(image: CGImage) {
        super.init()

        let maxW: CGFloat = 800
        let imgW = CGFloat(image.width), imgH = CGFloat(image.height)
        let scale = min(maxW / imgW, 1.0)
        let w = imgW * scale, h = imgH * scale

        panel = NSPanel(
            contentRect: NSRect(x: 0, y: 0, width: w, height: h),
            styleMask: [.titled, .closable, .resizable, .nonactivatingPanel],
            backing: .buffered, defer: false
        )
        panel.title = "Pinned Image"
        panel.isFloatingPanel = true
        panel.level = .floating
        panel.isReleasedWhenClosed = false
        panel.delegate = self

        let iv = PinnedImageView(image: image)
        iv.image = NSImage(cgImage: image, size: NSSize(width: w, height: h))
        iv.imageScaling = .scaleProportionallyUpOrDown
        iv.autoresizingMask = [.width, .height]
        panel.contentView = iv
    }

    func windowWillClose(_ notification: Notification) {
        Self.active.removeAll { $0 === self }
    }
}


// MARK: - PinnedImageView

/// A pinned capture is often the thing you want to send next, so the image
/// itself carries share / copy / save rather than making the user find the
/// original file.
private final class PinnedImageView: NSImageView {

    private let cgImage: CGImage

    init(image: CGImage) {
        self.cgImage = image
        super.init(frame: .zero)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) is not used") }

    override func rightMouseDown(with event: NSEvent) {
        let menu = NSMenu(title: "")
        menu.addItem(withTitle: "Share…", action: #selector(share), keyEquivalent: "").target = self
        menu.addItem(withTitle: "Copy Image", action: #selector(copyImage), keyEquivalent: "").target = self
        menu.addItem(withTitle: "Upload", action: #selector(upload), keyEquivalent: "").target = self
        menu.addItem(.separator())
        menu.addItem(withTitle: "Close", action: #selector(closePanel), keyEquivalent: "").target = self
        menu.popUp(positioning: nil, at: convert(event.locationInWindow, from: nil), in: self)
    }

    @objc private func share() {
        guard let image else { return }
        NSSharingServicePicker(items: [image]).show(relativeTo: bounds, of: self, preferredEdge: .minY)
    }

    @objc private func copyImage() {
        guard let image else { return }
        NSPasteboard.general.clearContents()
        NSPasteboard.general.writeObjects([image])
    }

    @objc private func upload() {
        MainActor.assumeIsolated {
            UploadService.shared.uploadImage(cgImage, named: "pinned.png")
        }
    }

    @objc private func closePanel() { window?.performClose(nil) }
}
