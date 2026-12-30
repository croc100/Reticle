import AppKit
import ReticleTools
import SwiftUI
import UniformTypeIdentifiers

/// The windows opened from the Tools menu, one of each.
@MainActor
enum ToolWindow: String {
    case combine = "Combine Images"
    case split = "Split Image"
    case cut = "Cut Out"
    case beautify = "Beautify Image"
    case checksum = "File Checksum"
    case convert = "Convert Video"
    case sheet = "Video Thumbnails"

    private static var open: [ToolWindow: NSWindow] = [:]

    func show() {
        let window = Self.open[self] ?? make()
        Self.open[self] = window
        NSApp.activate(ignoringOtherApps: true)
        window.makeKeyAndOrderFront(nil)
    }

    private func make() -> NSWindow {
        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 640, height: 520),
            styleMask: [.titled, .closable, .miniaturizable, .resizable],
            backing: .buffered, defer: false)
        window.title = rawValue
        window.contentViewController = NSHostingController(rootView: content)
        window.setContentSize(NSSize(width: 680, height: 520))
        window.isReleasedWhenClosed = false
        window.center()
        // Closing gives the images back instead of keeping them until quit.
        let tool = self
        var token: NSObjectProtocol?
        token = NotificationCenter.default.addObserver(
            forName: NSWindow.willCloseNotification, object: window, queue: .main
        ) { _ in
            if let token { NotificationCenter.default.removeObserver(token) }
            MainActor.assumeIsolated { Self.open[tool] = nil }
        }
        return window
    }

    @ViewBuilder private var content: some View {
        switch self {
        case .combine: CombineToolView()
        case .split: SplitToolView()
        case .cut: CutToolView()
        case .beautify: BeautifyToolView()
        case .checksum: ChecksumToolView()
        case .convert: ConvertToolView()
        case .sheet: SheetToolView()
        }
    }
}

// MARK: - Choosing files

@MainActor
enum ToolFiles {

    static func choose(_ types: [UTType], several: Bool = false) -> [URL] {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = types
        panel.allowsMultipleSelection = several
        return panel.runModal() == .OK ? panel.urls : []
    }

    static func save(as name: String, type: UTType) -> URL? {
        let panel = NSSavePanel()
        panel.nameFieldStringValue = name
        panel.allowedContentTypes = [type]
        return panel.runModal() == .OK ? panel.url : nil
    }

    static func imageOnClipboard() -> CGImage? {
        let image = NSPasteboard.general.readObjects(forClasses: [NSImage.self])?.first as? NSImage
        return image?.cgImage(forProposedRect: nil, context: nil, hints: nil)
    }
}

extension View {
    /// Accepts files dropped from Finder.
    func acceptsFiles(_ action: @escaping @MainActor ([URL]) -> Void) -> some View {
        dropDestination(for: URL.self) { urls, _ in
            let files = urls.filter(\.isFileURL)
            guard !files.isEmpty else { return false }
            action(files)
            return true
        }
    }
}

// MARK: - Shared pieces

/// Shown until a tool has something to work on.
struct ToolPlaceholder: View {
    let text: String
    let symbol: String

    var body: some View {
        VStack(spacing: 8) {
            Image(systemName: symbol).font(.system(size: 34)).foregroundStyle(.tertiary)
            Text(text).foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .contentShape(Rectangle())
    }
}

struct ToolPreview: View {
    let image: CGImage

    var body: some View {
        Image(decorative: image, scale: 1)
            .resizable()
            .aspectRatio(contentMode: .fit)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

/// What can be done with a finished image.
struct ImageActions: View {
    let image: CGImage?
    let name: String
    @Binding var problem: String?

    var body: some View {
        HStack {
            if let image {
                Text("\(image.width) × \(image.height)").font(.caption).foregroundStyle(.secondary)
            }
            if let problem {
                Text(problem).font(.caption).foregroundStyle(.red).lineLimit(2)
            }
            Spacer()
            Group {
                Button("Pin") { if let image { PinToScreenPanel.pin(image: image) } }
                Button("Upload") {
                    if let image { UploadService.shared.uploadImage(image, named: "\(name).png") }
                }
                Button("Copy") { copy() }
                Button("Save…") { save() }.buttonStyle(.borderedProminent)
            }
            .disabled(image == nil)
        }
    }

    private func copy() {
        guard let image, let data = ImageFile.pngData(image) else { return }
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setData(data, forType: .png)
    }

    private func save() {
        guard let image, let url = ToolFiles.save(as: "\(name).png", type: .png) else { return }
        do {
            try ImageFile.writePNG(image, to: url)
            problem = nil
        } catch {
            problem = error.localizedDescription
        }
    }
}
