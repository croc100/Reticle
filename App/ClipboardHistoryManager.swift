import AppKit
import Combine
import Defaults
import ReticleCore

// MARK: - ClipboardItem

enum ClipboardItem: Identifiable {
    case text(String)
    case image(NSImage)

    var id: String {
        switch self {
        case .text(let s):   return "t-\(s.prefix(40))"
        case .image(let i):  return "i-\(ObjectIdentifier(i).hashValue)"
        }
    }

    /// The bitmap behind an image entry, for OCR, pinning and uploads.
    var cgImage: CGImage? {
        guard case .image(let image) = self else { return nil }
        return image.cgImage(forProposedRect: nil, context: nil, hints: nil)
    }

    var displayText: String {
        switch self {
        case .text(let s):  return s.prefix(120).replacingOccurrences(of: "\n", with: " ")
        case .image(let i): return "Image \(Int(i.size.width))×\(Int(i.size.height))"
        }
    }
}

// MARK: - ClipboardHistoryManager

/// Polls `NSPasteboard.general` for changes and maintains a capped history.
@MainActor
final class ClipboardHistoryManager: ObservableObject {

    static let shared = ClipboardHistoryManager()

    @Published private(set) var items: [ClipboardItem] = []

    private var lastChangeCount: Int = NSPasteboard.general.changeCount
    private var timer: Timer?

    /// Configurable in Settings → General; trimming applies immediately.
    private var maxItems: Int { max(5, Defaults[.clipboardHistoryLimit]) }

    private init() { startPolling() }

    deinit { timer?.invalidate() }

    // MARK: - Poll

    private func startPolling() {
        timer = Timer.scheduledTimer(withTimeInterval: 0.5, repeats: true) { [weak self] _ in
            Task { @MainActor [weak self] in self?.checkPasteboard() }
        }
    }

    private func checkPasteboard() {
        let pb = NSPasteboard.general
        guard Defaults[.clipboardHistoryEnabled] else {
            // Still track the counter so re-enabling does not import a stale item.
            lastChangeCount = pb.changeCount
            return
        }
        guard pb.changeCount != lastChangeCount else { return }
        lastChangeCount = pb.changeCount

        // Skip passwords and other contents that password managers mark as
        // concealed or transient.
        if ClipboardPrivacy.shouldIgnore(types: pb.types) { return }

        if let str = pb.string(forType: .string), !str.isEmpty {
            push(.text(str))
        } else if let data = pb.data(forType: .tiff),
                  let img = NSImage(data: data) {
            push(.image(img))
        } else if let data = pb.data(forType: .png),
                  let img = NSImage(data: data) {
            push(.image(img))
        }
    }

    private func push(_ item: ClipboardItem) {
        // Deduplicate by id
        items.removeAll { $0.id == item.id }
        items.insert(item, at: 0)
        if items.count > maxItems { items = Array(items.prefix(maxItems)) }
    }

    // MARK: - Copy back

    func copyToClipboard(_ item: ClipboardItem) {
        let pb = NSPasteboard.general
        pb.clearContents()
        switch item {
        case .text(let s):   pb.setString(s, forType: .string)
        case .image(let i):
            if let tiff = i.tiffRepresentation { pb.setData(tiff, forType: .tiff) }
        }
        // Don't push back — it would show as a duplicate
        lastChangeCount = pb.changeCount
    }

    func clear() { items.removeAll() }

    func remove(_ item: ClipboardItem) {
        items.removeAll { $0.id == item.id }
    }

    /// Drops entries over the configured limit — called when the limit changes.
    func applyLimit() {
        if items.count > maxItems { items = Array(items.prefix(maxItems)) }
    }
}
