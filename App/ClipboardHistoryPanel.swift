import AppKit
import Defaults
import ReticleVision
import SwiftUI

// MARK: - ClipboardHistoryPanel

/// Floating panel that shows clipboard history — opens from menu bar or ⌘⇧V.
@MainActor
final class ClipboardHistoryPanel {
    static let shared = ClipboardHistoryPanel()
    private var panel: NSPanel?

    private init() {}

    func toggle() {
        if let p = panel, p.isVisible { p.orderOut(nil); return }
        show()
    }

    func show() {
        let view = ClipboardHistoryView { [weak self] in self?.panel?.orderOut(nil) }
        let hosting = NSHostingController(rootView: view)

        let p = NSPanel(
            contentRect: NSRect(x: 0, y: 0, width: 340, height: 480),
            styleMask: [.titled, .closable, .resizable, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        p.title = "Clipboard History"
        p.contentViewController = hosting
        p.level = .floating
        p.isReleasedWhenClosed = false
        p.hidesOnDeactivate = false
        p.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]

        // Position near top-right
        if let screen = NSScreen.main {
            let x = screen.visibleFrame.maxX - 360
            let y = screen.visibleFrame.maxY - 520
            p.setFrameOrigin(NSPoint(x: x, y: y))
        }

        p.makeKeyAndOrderFront(nil)
        panel = p
    }
}

// MARK: - ClipboardHistoryView

private struct ClipboardHistoryView: View {
    @StateObject private var manager = ClipboardHistoryManager.shared
    let onClose: () -> Void

    @State private var searchText = ""
    @Default(.clipboardHistoryLimit) private var limit

    private var filtered: [ClipboardItem] {
        guard !searchText.isEmpty else { return manager.items }
        return manager.items.filter { $0.displayText.localizedCaseInsensitiveContains(searchText) }
    }

    var body: some View {
        VStack(spacing: 0) {
            // Search bar
            HStack {
                Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
                TextField("Search", text: $searchText)
                    .textFieldStyle(.plain)
                if !searchText.isEmpty {
                    Button { searchText = "" } label: {
                        Image(systemName: "xmark.circle.fill").foregroundStyle(.secondary)
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(8)
            .background(Color(NSColor.controlBackgroundColor))

            Divider()

            if filtered.isEmpty {
                Spacer()
                VStack(spacing: 8) {
                    Image(systemName: "clipboard").font(.largeTitle).foregroundStyle(.tertiary)
                    Text(manager.items.isEmpty ? "No clipboard history yet" : "No results")
                        .foregroundStyle(.secondary)
                }
                Spacer()
            } else {
                List(filtered) { item in
                    ClipboardRowView(item: item) {
                        ClipboardHistoryManager.shared.copyToClipboard(item)
                    }
                    .contextMenu { ClipboardItemActions(item: item) }
                }
                .listStyle(.plain)
            }

            Divider()

            // Footer
            HStack {
                Text("\(manager.items.count) / \(limit) items")
                    .font(.caption).foregroundStyle(.secondary)
                Spacer()
                Button("Clear All") { manager.clear() }
                    .buttonStyle(.plain)
                    .foregroundStyle(.red)
                    .font(.caption)
            }
            .padding(8)
        }
    }
}

// MARK: - ClipboardRowView

private struct ClipboardRowView: View {
    let item: ClipboardItem
    let onCopy: () -> Void

    @State private var isHovered = false

    var body: some View {
        HStack(spacing: 8) {
            // Icon / thumbnail
            Group {
                switch item {
                case .text:
                    Image(systemName: "doc.text").frame(width: 32, height: 32)
                        .foregroundStyle(.secondary)
                case .image(let img):
                    Image(nsImage: img)
                        .resizable().scaledToFill()
                        .frame(width: 32, height: 32)
                        .clipShape(RoundedRectangle(cornerRadius: 4))
                }
            }

            // Content
            VStack(alignment: .leading, spacing: 2) {
                Text(item.displayText)
                    .lineLimit(2)
                    .font(.system(size: 12))
                Text(typeLabel)
                    .font(.caption2).foregroundStyle(.tertiary)
            }

            Spacer()

            if isHovered {
                Button(action: onCopy) {
                    Image(systemName: "doc.on.doc")
                        .font(.system(size: 12))
                }
                .buttonStyle(.borderless)
                .help("Copy to clipboard")
            }
        }
        .padding(.vertical, 4)
        .contentShape(Rectangle())
        .onHover { isHovered = $0 }
        .onTapGesture(count: 2) { onCopy() }
    }

    private var typeLabel: String {
        switch item {
        case .text(let s): return "\(s.count) characters"
        case .image(let i): return "Image \(Int(i.size.width))×\(Int(i.size.height))"
        }
    }
}

// MARK: - ClipboardItemActions

/// What you can do with a clipboard entry without leaving the list: the
/// shortest path from "I copied that earlier" to a link, a pin, or text.
private struct ClipboardItemActions: View {
    let item: ClipboardItem

    var body: some View {
        Button("Copy") { ClipboardHistoryManager.shared.copyToClipboard(item) }

        if case .text(let text) = item {
            if let url = URL(string: text.trimmingCharacters(in: .whitespacesAndNewlines)),
               url.scheme?.hasPrefix("http") == true {
                Button("Open Link") { NSWorkspace.shared.open(url) }
            }
            Divider()
            Button("Upload as Text File") { UploadService.shared.uploadText(text) }
        }

        if let image = item.cgImage {
            Divider()
            Button("Upload") { UploadService.shared.uploadImage(image, named: "clipboard.png") }
            Button("Pin to Screen") { PinToScreenPanel.pin(image: image) }
            Button("Extract Text (OCR)") { runOCR(on: image) }
            Button("Save as PNG…") { save(image) }
        }

        Divider()
        Button("Delete", role: .destructive) { ClipboardHistoryManager.shared.remove(item) }
    }

    // MARK: Actions

    private func runOCR(on image: CGImage) {
        Task {
            let languages = Defaults[.ocrLanguages]
            do {
                let text = try await OCRProcessor(languages: languages).recognizeText(in: image)
                OCRResultPanel.shared.show(text: text)
            } catch {
                OCRResultPanel.shared.show(text: "OCR failed: \(error.localizedDescription)")
            }
        }
    }

    private func save(_ image: CGImage) {
        let panel = NSSavePanel()
        panel.nameFieldStringValue = "clipboard.png"
        panel.allowedContentTypes = [.png]
        guard panel.runModal() == .OK, let url = panel.url,
              let data = NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:])
        else { return }
        try? data.write(to: url, options: .atomic)
    }
}
