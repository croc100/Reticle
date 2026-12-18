import AppKit
import SwiftUI

// MARK: - Panel

/// Floating "Uploads" window — the queue ShareX keeps in its main window.
@MainActor
final class UploadActivityPanel {

    static let shared = UploadActivityPanel()
    private init() {}

    private var panel: NSPanel?

    func toggle() {
        if let panel, panel.isVisible { panel.orderOut(nil); return }
        show()
    }

    func show() {
        if let panel {
            panel.makeKeyAndOrderFront(nil)
            NSApp.activate(ignoringOtherApps: true)
            return
        }
        let created = NSPanel(
            contentRect: NSRect(x: 0, y: 0, width: 420, height: 380),
            styleMask: [.titled, .closable, .resizable, .nonactivatingPanel],
            backing: .buffered, defer: false)
        created.title = "Uploads"
        created.contentViewController = NSHostingController(rootView: UploadActivityView())
        created.isReleasedWhenClosed = false
        created.level = .floating
        created.hidesOnDeactivate = false
        created.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        if let screen = NSScreen.main {
            created.setFrameOrigin(NSPoint(
                x: screen.visibleFrame.maxX - 440,
                y: screen.visibleFrame.maxY - 420))
        }
        panel = created
        created.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
    }
}

// MARK: - View

private struct UploadActivityView: View {
    @ObservedObject private var center = UploadActivityCenter.shared

    var body: some View {
        VStack(spacing: 0) {
            if center.items.isEmpty {
                Spacer()
                VStack(spacing: 8) {
                    Image(systemName: "arrow.up.circle")
                        .font(.system(size: 42, weight: .ultraLight))
                        .foregroundStyle(.tertiary)
                    Text("No uploads yet").foregroundStyle(.secondary)
                }
                Spacer()
            } else {
                ScrollView {
                    LazyVStack(spacing: 0) {
                        ForEach(center.items) { item in
                            UploadRow(item: item)
                            Divider()
                        }
                    }
                }
            }

            Divider()
            HStack {
                Text(statusLine)
                    .font(.caption).foregroundStyle(.secondary)
                Spacer()
                if center.activeCount > 0 {
                    Button("Cancel All") { center.cancelAll() }
                        .controlSize(.small)
                }
                Button("Clear Finished") { center.clearFinished() }
                    .controlSize(.small)
                    .disabled(center.items.allSatisfy { $0.state.isUploading })
            }
            .padding(.horizontal, 12).padding(.vertical, 8)
        }
        .frame(minWidth: 360, minHeight: 240)
    }

    private var statusLine: String {
        let active = center.activeCount
        if active > 0 { return "\(active) uploading" }
        return "\(center.items.count) finished"
    }
}

// MARK: - Row

private struct UploadRow: View {
    let item: UploadActivityCenter.Item
    @ObservedObject private var center = UploadActivityCenter.shared
    @State private var hovered = false

    var body: some View {
        HStack(spacing: 10) {
            icon
                .frame(width: 22)

            VStack(alignment: .leading, spacing: 3) {
                Text(item.filename.isEmpty ? item.destination : item.filename)
                    .font(.system(size: 12, weight: .medium))
                    .lineLimit(1).truncationMode(.middle)

                if item.state.isUploading {
                    if let fraction = item.fraction {
                        ProgressView(value: fraction)
                            .progressViewStyle(.linear)
                            .controlSize(.small)
                    } else {
                        ProgressView()
                            .progressViewStyle(.linear)
                            .controlSize(.small)
                    }
                }

                Text(subtitle)
                    .font(.caption2)
                    .foregroundStyle(item.state == .failed ? .red : .secondary)
                    .lineLimit(2)
            }

            Spacer(minLength: 4)

            actions
        }
        .padding(.horizontal, 12).padding(.vertical, 8)
        .background(hovered ? Color.primary.opacity(0.05) : .clear)
        .onHover { hovered = $0 }
    }

    @ViewBuilder
    private var icon: some View {
        switch item.state {
        case .uploading:  Image(systemName: "arrow.up.circle").foregroundStyle(.tint)
        case .succeeded:  Image(systemName: "checkmark.circle.fill").foregroundStyle(.green)
        case .failed:     Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(.red)
        case .cancelled:  Image(systemName: "slash.circle").foregroundStyle(.secondary)
        }
    }

    private var subtitle: String {
        switch item.state {
        case .uploading(let fraction):
            let percent = fraction.map { " · \(Int($0 * 100))%" } ?? ""
            return "\(item.destination)\(percent)\(sizeSuffix)"
        case .succeeded:
            return item.link?.absoluteString ?? item.destination
        case .failed:
            return item.message ?? "Failed"
        case .cancelled:
            return "Cancelled"
        }
    }

    private var sizeSuffix: String {
        guard item.byteCount > 0 else { return "" }
        let formatted = ByteCountFormatter.string(fromByteCount: Int64(item.byteCount), countStyle: .file)
        return " · \(formatted)"
    }

    @ViewBuilder
    private var actions: some View {
        switch item.state {
        case .uploading:
            Button("Cancel") { center.cancel(id: item.id) }
                .controlSize(.small)
        case .succeeded:
            if let link = item.link {
                Button {
                    NSPasteboard.general.clearContents()
                    NSPasteboard.general.setString(UploadService.format(link), forType: .string)
                } label: {
                    Image(systemName: "doc.on.doc")
                }
                .buttonStyle(.borderless)
                .help("Copy link")
                Button {
                    NSWorkspace.shared.open(link)
                } label: {
                    Image(systemName: "arrow.up.right.square")
                }
                .buttonStyle(.borderless)
                .help("Open link")
            }
        case .failed, .cancelled:
            if center.canRetry(item.id) {
                Button("Retry") { center.retry(id: item.id) }
                    .controlSize(.small)
            } else {
                Button {
                    center.remove(id: item.id)
                } label: {
                    Image(systemName: "xmark")
                }
                .buttonStyle(.borderless)
                .help("Dismiss")
            }
        }
    }
}
