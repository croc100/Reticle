import AppKit
import ReticleTools

/// A captured image that floats above every window, without a frame.
///
/// Drag to move, scroll to zoom, ⌥-scroll to make it see-through, double-click
/// or press Esc to close. Any number can be pinned at once.
@MainActor
final class PinToScreenPanel: NSPanel {

    // Retains all pinned panels until they are closed.
    private static var active: [PinToScreenPanel] = []

    private let image: CGImage
    private let naturalSize: CGSize

    /// Pins at the size the image had on screen, shrunk only if it would not fit.
    /// - Parameter origin: where to put its lower left corner, in screen
    ///   coordinates; the middle of the screen when nil.
    static func pin(image: CGImage, scaleFactor: CGFloat? = nil, at origin: CGPoint? = nil) {
        let scale = scaleFactor ?? NSScreen.main?.backingScaleFactor ?? 2
        let panel = PinToScreenPanel(image: image, scaleFactor: scale)
        active.append(panel)
        if let origin {
            panel.setFrameOrigin(origin)
        } else {
            panel.center()
        }
        panel.makeKeyAndOrderFront(nil)
    }

    static func closeAll() {
        for panel in active { panel.close() }
    }

    static var hasPins: Bool { !active.isEmpty }

    private init(image: CGImage, scaleFactor: CGFloat) {
        self.image = image
        let available = NSScreen.main?.visibleFrame.size ?? CGSize(width: 1000, height: 700)
        let width = max(1, CGFloat(image.width) / scaleFactor)
        let height = max(1, CGFloat(image.height) / scaleFactor)
        let scale = min(available.width * 0.8 / width, available.height * 0.8 / height, 1)
        naturalSize = CGSize(width: width * scale, height: height * scale)

        super.init(
            contentRect: NSRect(origin: .zero, size: naturalSize),
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered, defer: false)
        title = "Pinned Image"
        level = .floating
        isFloatingPanel = true
        hidesOnDeactivate = false
        isReleasedWhenClosed = false
        isMovableByWindowBackground = true
        hasShadow = true
        backgroundColor = .clear
        isOpaque = false
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        let view = PinnedImageView(frame: NSRect(origin: .zero, size: naturalSize))
        view.wantsLayer = true
        view.layer?.contents = image
        view.layer?.contentsGravity = .resize
        view.layer?.borderWidth = 0.5
        view.layer?.borderColor = NSColor.separatorColor.cgColor
        view.setAccessibilityLabel("Pinned image")
        contentView = view
    }

    /// A window without a frame refuses the keyboard unless told otherwise.
    override var canBecomeKey: Bool { true }

    override func close() {
        super.close()
        Self.active.removeAll { $0 === self }
    }

    override func cancelOperation(_ sender: Any?) { close() }

    override func keyDown(with event: NSEvent) {
        switch event.charactersIgnoringModifiers {
        case "\u{1b}": close()
        case "c" where event.modifierFlags.contains(.command): copyImage()
        case "w" where event.modifierFlags.contains(.command): close()
        case "0": show(at: 1)
        default: super.keyDown(with: event)
        }
    }

    // MARK: - Zoom and opacity

    fileprivate func scroll(_ event: NSEvent) {
        let amount = event.hasPreciseScrollingDeltas ? event.scrollingDeltaY / 200 : event.scrollingDeltaY / 20
        guard amount != 0 else { return }
        if event.modifierFlags.contains(.option) {
            alphaValue = min(1, max(0.2, alphaValue + amount))
        } else {
            show(at: frame.width / naturalSize.width * (1 + amount))
        }
    }

    /// Resizes around the middle.
    fileprivate func show(at zoom: CGFloat) {
        let smallest = min(1, 40 / min(naturalSize.width, naturalSize.height))
        let zoom = min(5, max(smallest, zoom))
        let size = CGSize(width: naturalSize.width * zoom, height: naturalSize.height * zoom)
        setFrame(NSRect(
            x: frame.midX - size.width / 2, y: frame.midY - size.height / 2,
            width: size.width, height: size.height), display: true)
    }

    // MARK: - Menu

    fileprivate func makeMenu() -> NSMenu {
        let menu = NSMenu()
        menu.addItem(withTitle: "Share…", action: #selector(share), keyEquivalent: "").target = self
        menu.addItem(withTitle: "Copy Image", action: #selector(copyImage), keyEquivalent: "").target = self
        menu.addItem(withTitle: "Upload", action: #selector(upload), keyEquivalent: "").target = self
        menu.addItem(.separator())
        menu.addItem(withTitle: "Original Size", action: #selector(resetSize), keyEquivalent: "").target = self
        menu.addItem(.separator())
        menu.addItem(withTitle: "Close", action: #selector(closePin), keyEquivalent: "").target = self
        if Self.active.count > 1 {
            menu.addItem(withTitle: "Close All", action: #selector(closeEvery), keyEquivalent: "").target = self
        }
        return menu
    }

    @objc private func share() {
        guard let contentView else { return }
        NSSharingServicePicker(items: [NSImage(cgImage: image, size: .zero)])
            .show(relativeTo: contentView.bounds, of: contentView, preferredEdge: .minY)
    }

    @objc private func copyImage() {
        guard let data = ImageFile.pngData(image) else { return }
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setData(data, forType: .png)
    }

    @objc private func upload() { UploadService.shared.uploadImage(image, named: "pinned.png") }

    @objc private func resetSize() {
        alphaValue = 1
        show(at: 1)
    }

    @objc private func closePin() { close() }

    @objc private func closeEvery() { Self.closeAll() }
}

// MARK: - PinnedImageView

private final class PinnedImageView: NSView {

    private var pin: PinToScreenPanel? { window as? PinToScreenPanel }

    override var mouseDownCanMoveWindow: Bool { true }

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    override func scrollWheel(with event: NSEvent) { pin?.scroll(event) }

    override func mouseUp(with event: NSEvent) {
        if event.clickCount == 2 { pin?.close() }
    }

    override func rightMouseDown(with event: NSEvent) {
        guard let menu = pin?.makeMenu() else { return }
        NSMenu.popUpContextMenu(menu, with: event, for: self)
    }
}
