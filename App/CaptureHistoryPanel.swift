import AppKit
import ReticleCore
import SwiftUI

// MARK: - CaptureHistoryPanel

/// Floating panel showing a grid of past captures.
final class CaptureHistoryPanel: NSPanel {

    static let shared = CaptureHistoryPanel()

    private init() {
        super.init(contentRect: NSRect(x: 0, y: 0, width: 640, height: 480),
                   styleMask: [.titled, .closable, .miniaturizable, .resizable, .nonactivatingPanel],
                   backing: .buffered, defer: true)
        title = "Capture History"
        isMovableByWindowBackground = true
        isFloatingPanel = false
        hidesOnDeactivate = false
        contentView = NSHostingView(rootView: HistoryView())
        center()
    }

    func toggle() {
        // Open but behind another app counts as closed: the user cannot see it.
        if isVisible, NSApp.isActive { orderOut(nil); return }
        makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
    }
}

// MARK: - HistoryView

private struct HistoryView: View {
    @ObservedObject private var mgr = CaptureHistoryManager.shared
    @State private var query = ""
    @State private var confirmsClear = false
    private let columns = [GridItem(.adaptive(minimum: 160, maximum: 220), spacing: 12)]

    /// Filename, title, destination and uploaded link are all searchable —
    /// finding "the link I pasted last week" is the point of a history.
    private var items: [HistoryItem] {
        let needle = query.trimmingCharacters(in: .whitespaces).lowercased()
        guard !needle.isEmpty else { return mgr.items }
        return mgr.items.filter { item in
            let haystack = [
                item.title,
                item.filePath ?? "",
                item.uploadURL ?? "",
                item.destination ?? "",
                item.searchText ?? "",
            ].joined(separator: " ").lowercased()
            return haystack.contains(needle)
        }
    }

    var body: some View {
        VStack(spacing: 0) {
            // Toolbar
            HStack {
                Text("\(items.count) captures")
                    .font(.caption).foregroundStyle(.secondary)
                TextField("Search", text: $query)
                    .textFieldStyle(.roundedBorder)
                    .frame(maxWidth: 220)
                Spacer()
                Button("Clear All") { confirmsClear = true }
                .confirmationDialog("Clear the capture history?", isPresented: $confirmsClear) {
                    Button("Clear History", role: .destructive) { mgr.clear() }
                } message: {
                    Text("Saved files stay where they are. Upload and deletion links are lost.")
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
                .disabled(mgr.items.isEmpty)
            }
            .padding(.horizontal, 14).padding(.vertical, 8)
            .background(.regularMaterial)

            Divider()

            if items.isEmpty {
                Spacer()
                VStack(spacing: 8) {
                    Image(systemName: "photo.on.rectangle.angled")
                        .font(.system(size: 48, weight: .ultraLight))
                        .foregroundStyle(.tertiary)
                    Text(query.isEmpty ? "No captures yet" : "No matches")
                        .font(.title3).foregroundStyle(.secondary)
                }
                Spacer()
            } else {
                ScrollView {
                    LazyVGrid(columns: columns, spacing: 12) {
                        ForEach(items) { item in
                            HistoryItemCell(item: item)
                                .contextMenu {
                                    if let link = item.uploadURL, let uploaded = URL(string: link) {
                                        Button("Copy Link") {
                                            NSPasteboard.general.clearContents()
                                            NSPasteboard.general.setString(
                                                UploadService.format(uploaded), forType: .string)
                                        }
                                        Button("Open Link") { NSWorkspace.shared.open(uploaded) }
                                        if let deletion = item.deletionURL.flatMap(URL.init(string:)) {
                                            Button("Open Deletion Link") { NSWorkspace.shared.open(deletion) }
                                        }
                                        Divider()
                                    }
                                    if let url = item.fileURL, item.uploadURL == nil {
                                        Button("Upload") { UploadService.shared.uploadFile(at: url) }
                                        Divider()
                                    }
                                    if let url = item.fileURL {
                                        ShareLink("Share…", item: url)
                                    }
                                    if let link = item.uploadURL.flatMap(URL.init(string:)) {
                                        ShareLink("Share Link…", item: link)
                                    }
                                    if let url = item.fileURL {
                                        Button("Reveal in Finder") {
                                            NSWorkspace.shared.activateFileViewerSelecting([url])
                                        }
                                        Button("Copy File Path") {
                                            NSPasteboard.general.clearContents()
                                            NSPasteboard.general.setString(url.path, forType: .string)
                                        }
                                        Divider()
                                    }
                                    Button("Copy to Clipboard") {
                                        if let url = item.fileURL,
                                           let img = NSImage(contentsOf: url) {
                                            NSPasteboard.general.clearContents()
                                            NSPasteboard.general.writeObjects([img])
                                        }
                                    }
                                    .disabled(item.fileURL == nil)
                                    Divider()
                                    Button("Delete", role: .destructive) {
                                        mgr.remove(id: item.id)
                                    }
                                }
                        }
                    }
                    .padding(14)
                }
            }
        }
    }
}

// MARK: - HistoryItemCell

private struct HistoryItemCell: View {
    let item: HistoryItem
    @State private var hovered = false

    private var thumbnail: NSImage? {
        guard let data = item.thumbnailData else { return nil }
        return NSImage(data: data)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            ZStack {
                RoundedRectangle(cornerRadius: 6)
                    .fill(Color.secondary.opacity(0.12))
                    .aspectRatio(4/3, contentMode: .fit)
                if let img = thumbnail {
                    Image(nsImage: img)
                        .resizable()
                        .scaledToFit()
                        .clipShape(RoundedRectangle(cornerRadius: 6))
                } else if item.fileURL != nil {
                    Image(systemName: "photo")
                        .font(.system(size: 32, weight: .ultraLight))
                        .foregroundStyle(.tertiary)
                } else {
                    Image(systemName: "clock")
                        .font(.system(size: 32, weight: .ultraLight))
                        .foregroundStyle(.tertiary)
                }
            }
            VStack(alignment: .leading, spacing: 2) {
                Text(item.capturedAt, style: .relative)
                    .font(.caption2).foregroundStyle(.secondary)
                Text("\(item.widthPx) × \(item.heightPx)")
                    .font(.caption).monospacedDigit().foregroundStyle(.primary)
                if let url = item.fileURL {
                    Text(url.lastPathComponent)
                        .font(.caption2).foregroundStyle(.secondary)
                        .lineLimit(1).truncationMode(.middle)
                }
                if let link = item.uploadURL {
                    Label(link, systemImage: "link")
                        .font(.caption2)
                        .foregroundStyle(.tint)
                        .lineLimit(1).truncationMode(.middle)
                        .help(item.destination.map { "Uploaded to \($0)" } ?? link)
                }
            }
            .padding(.horizontal, 4)
        }
        .padding(6)
        .background(hovered ? Color.primary.opacity(0.06) : .clear,
                    in: RoundedRectangle(cornerRadius: 8))
        .onHover { hovered = $0 }
        .onTapGesture(count: 2) {
            if let url = item.fileURL { NSWorkspace.shared.open(url) }
        }
    }
}
