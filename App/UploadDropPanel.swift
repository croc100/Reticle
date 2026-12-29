import AppKit
import Defaults
import ReticleCapture
import UniformTypeIdentifiers

/// ShareX's "Drop here" target: a small floating window that uploads anything
/// dropped on it.  Visibility is remembered across launches.
@MainActor
final class UploadDropPanel: NSObject, NSWindowDelegate {

    static let shared = UploadDropPanel()
    private override init() { super.init() }

    private var panel: NSPanel?

    var isVisible: Bool { panel?.isVisible ?? false }

    func toggle() {
        if isVisible { hide() } else { show() }
    }

    func show() {
        Defaults[.dropZoneVisible] = true
        if let panel {
            panel.orderFrontRegardless()
            return
        }
        let size = NSSize(width: 150, height: 150)
        let created = NSPanel(
            contentRect: NSRect(origin: .zero, size: size),
            styleMask: [.borderless, .nonactivatingPanel, .resizable],
            backing: .buffered, defer: false)
        created.isFloatingPanel = true
        created.level = .floating
        created.backgroundColor = .clear
        created.isOpaque = false
        created.hasShadow = true
        created.isMovableByWindowBackground = true
        created.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        created.isReleasedWhenClosed = false
        created.delegate = self
        created.contentView = DropTargetView(frame: NSRect(origin: .zero, size: size))

        // Bottom-right of the main screen, clear of the Dock.
        if let screen = NSScreen.main {
            let frame = screen.visibleFrame
            created.setFrameOrigin(NSPoint(x: frame.maxX - size.width - 24, y: frame.minY + 24))
        }
        HiddenWindows.add(created)
        panel = created
        created.orderFrontRegardless()
    }

    func hide() {
        Defaults[.dropZoneVisible] = false
        panel?.orderOut(nil)
    }

    /// Restores the drop zone on launch when it was left open.
    func restoreIfNeeded() {
        if Defaults[.dropZoneVisible] { show() }
    }
}

// MARK: - Drop target

/// Borderless rounded view that accepts files, images and text.
private final class DropTargetView: NSView {

    private var isHighlighted = false { didSet { needsDisplay = true } }

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        registerForDraggedTypes([.fileURL, .png, .tiff, .string])
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) is not used") }

    // MARK: Drawing

    override func draw(_ dirtyRect: NSRect) {
        let inset = bounds.insetBy(dx: 6, dy: 6)
        let path = NSBezierPath(roundedRect: inset, xRadius: 16, yRadius: 16)

        (isHighlighted ? NSColor.controlAccentColor.withAlphaComponent(0.85)
                       : NSColor.black.withAlphaComponent(0.62)).setFill()
        path.fill()

        NSColor.white.withAlphaComponent(isHighlighted ? 0.9 : 0.35).setStroke()
        path.lineWidth = 2
        path.setLineDash([6, 4], count: 2, phase: 0)
        path.stroke()

        let title = "Drop to\nUpload"
        let style = NSMutableParagraphStyle()
        style.alignment = .center
        let attributes: [NSAttributedString.Key: Any] = [
            .font: NSFont.systemFont(ofSize: 13, weight: .semibold),
            .foregroundColor: NSColor.white.withAlphaComponent(0.9),
            .paragraphStyle: style,
        ]
        let text = NSAttributedString(string: title, attributes: attributes)
        let textSize = text.size()
        text.draw(at: NSPoint(x: inset.midX - textSize.width / 2, y: inset.midY - textSize.height / 2))
    }

    // MARK: Dragging

    override func draggingEntered(_ sender: any NSDraggingInfo) -> NSDragOperation {
        isHighlighted = true
        return .copy
    }

    override func draggingExited(_ sender: (any NSDraggingInfo)?) { isHighlighted = false }

    override func draggingEnded(_ sender: any NSDraggingInfo) { isHighlighted = false }

    override func performDragOperation(_ sender: any NSDraggingInfo) -> Bool {
        isHighlighted = false
        let pasteboard = sender.draggingPasteboard

        if let urls = pasteboard.readObjects(forClasses: [NSURL.self]) as? [URL],
           urls.contains(where: \.isFileURL) {
            for url in urls where url.isFileURL {
                MainActor.assumeIsolated { UploadService.shared.uploadFile(at: url) }
            }
            return true
        }

        // An image dragged straight out of another app — uploaded from the drag
        // pasteboard, so the user's clipboard is left alone.
        if let image = pasteboard.readObjects(forClasses: [NSImage.self])?.first as? NSImage,
           let cgImage = image.cgImage(forProposedRect: nil, context: nil, hints: nil) {
            MainActor.assumeIsolated { UploadService.shared.uploadImage(cgImage, named: "dropped.png") }
            return true
        }

        if let text = pasteboard.string(forType: .string), !text.isEmpty {
            MainActor.assumeIsolated { UploadService.shared.uploadText(text, named: "dropped.txt") }
            return true
        }

        return false
    }

    // MARK: Interaction

    /// Right-click hides the zone, matching ShareX's drop-target behaviour.
    override func rightMouseDown(with event: NSEvent) {
        MainActor.assumeIsolated { UploadDropPanel.shared.hide() }
    }
}
