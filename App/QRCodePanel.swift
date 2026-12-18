import AppKit
import ReticleVision
import SwiftUI

// MARK: - Panel

/// ShareX's QR tool: generate a code from text, or show what a capture decoded to.
@MainActor
final class QRCodePanel {

    static let shared = QRCodePanel()
    private init() {}

    private var panel: NSPanel?
    private let model = QRCodeModel()

    /// Opens the generator, pre-filled with the clipboard's text when there is any.
    func showGenerator(text: String? = nil) {
        let seed = text ?? NSPasteboard.general.string(forType: .string) ?? ""
        model.text = seed
        model.decoded = []
        model.regenerate()
        present(title: "QR Code")
    }

    /// Shows what a capture decoded to.  Falls back to a clear "nothing found"
    /// state rather than an empty window.
    func show(decoded codes: [QRCodeTool.Barcode]) {
        model.decoded = codes
        model.didScan = true
        if let first = codes.first {
            model.text = first.payload
            model.regenerate()
        }
        present(title: codes.isEmpty ? "No Code Found" : "Scanned Code")
    }

    private func present(title: String) {
        if let panel {
            panel.title = title
            panel.makeKeyAndOrderFront(nil)
            NSApp.activate(ignoringOtherApps: true)
            return
        }
        let created = NSPanel(
            contentRect: NSRect(x: 0, y: 0, width: 420, height: 520),
            styleMask: [.titled, .closable, .resizable],
            backing: .buffered, defer: false)
        created.title = title
        created.contentViewController = NSHostingController(rootView: QRCodeView(model: model))
        created.isReleasedWhenClosed = false
        created.level = .floating
        created.center()
        panel = created
        created.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
    }
}

// MARK: - Model

@MainActor
private final class QRCodeModel: ObservableObject {
    @Published var text = ""
    @Published var image: CGImage?
    @Published var decoded: [QRCodeTool.Barcode] = []
    @Published var didScan = false
    @Published var error: String?

    func regenerate() {
        guard !text.isEmpty else {
            image = nil
            return
        }
        do {
            image = try QRCodeTool.generate(text: text)
            error = nil
        } catch {
            image = nil
            self.error = error.localizedDescription
        }
    }

    func copyImage() {
        guard let image else { return }
        let nsImage = NSImage(cgImage: image, size: NSSize(width: image.width, height: image.height))
        NSPasteboard.general.clearContents()
        NSPasteboard.general.writeObjects([nsImage])
    }

    func saveImage() {
        guard let image, let data = ReticleVision.QRCodeTool.pngData(from: image) else { return }
        let panel = NSSavePanel()
        panel.nameFieldStringValue = "qrcode.png"
        panel.allowedContentTypes = [.png]
        guard panel.runModal() == .OK, let url = panel.url else { return }
        try? data.write(to: url, options: .atomic)
    }
}

// MARK: - View

private struct QRCodeView: View {
    @ObservedObject fileprivate var model: QRCodeModel

    var body: some View {
        VStack(spacing: 12) {
            if let image = model.image {
                Image(decorative: image, scale: 1)
                    .resizable()
                    .interpolation(.none)
                    .aspectRatio(contentMode: .fit)
                    .frame(maxWidth: .infinity, maxHeight: 280)
                    .padding(8)
                    .background(Color.white)
                    .clipShape(RoundedRectangle(cornerRadius: 8))
            } else {
                RoundedRectangle(cornerRadius: 8)
                    .strokeBorder(style: StrokeStyle(lineWidth: 1, dash: [4]))
                    .frame(height: 200)
                    .overlay(Text(model.error ?? "Type something to encode")
                        .font(.caption).foregroundStyle(.secondary))
            }

            if model.didScan {
                scanResults
            }

            TextField("Text or URL", text: $model.text, axis: .vertical)
                .lineLimit(1...4)
                .textFieldStyle(.roundedBorder)
                .onSubmit { model.regenerate() }
                .onChange(of: model.text) { _ in model.regenerate() }

            HStack {
                if let url = URL(string: model.text), url.scheme?.hasPrefix("http") == true {
                    Button("Open Link") { NSWorkspace.shared.open(url) }
                }
                Spacer()
                Button("Copy Text") {
                    NSPasteboard.general.clearContents()
                    NSPasteboard.general.setString(model.text, forType: .string)
                }
                .disabled(model.text.isEmpty)
                Button("Copy Image") { model.copyImage() }
                    .disabled(model.image == nil)
                Button("Save…") { model.saveImage() }
                    .buttonStyle(.borderedProminent)
                    .disabled(model.image == nil)
            }
        }
        .padding(16)
        .frame(minWidth: 360, minHeight: 420)
    }

    private var scanResults: some View {
        VStack(alignment: .leading, spacing: 4) {
            if model.decoded.isEmpty {
                Label("No QR code or barcode found in the capture.", systemImage: "questionmark.circle")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            } else {
                ForEach(model.decoded) { code in
                    HStack(spacing: 6) {
                        Text(code.symbology)
                            .font(.caption2.monospaced())
                            .padding(.horizontal, 5).padding(.vertical, 2)
                            .background(Color.secondary.opacity(0.15))
                            .clipShape(Capsule())
                        Text(code.payload)
                            .font(.caption)
                            .lineLimit(2)
                            .textSelection(.enabled)
                        Spacer()
                    }
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}
