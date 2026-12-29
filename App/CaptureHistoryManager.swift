import AppKit
import ReticleCore
import Foundation

// MARK: - CaptureHistoryManager

/// Persists a flat list of capture history items as JSON in Application Support.
/// Thread-safe: all mutations happen on the main actor.
@MainActor
final class CaptureHistoryManager: ObservableObject {

    static let shared = CaptureHistoryManager()

    @Published private(set) var items: [HistoryItem] = []

    /// Maximum number of entries to keep. Oldest are dropped first.
    var maxItems: Int = 200

    private let storageURL: URL = {
        let support = FileManager.default.urls(for: .applicationSupportDirectory,
                                               in: .userDomainMask)[0]
        let dir = support.appendingPathComponent("Reticle", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir.appendingPathComponent("captureHistory.json")
    }()

    private init() { load() }

    // MARK: - Public API

    func add(_ item: HistoryItem) {
        items.insert(item, at: 0)
        var dropped: [UUID] = []
        if items.count > maxItems {
            dropped = items.dropFirst(maxItems).map(\.id)
            items = Array(items.prefix(maxItems))
        }
        save()
        SpotlightIndexer.index(item)
        SpotlightIndexer.remove(ids: dropped)
    }

    /// Stamps the link an upload returned onto an existing entry.
    func attachUpload(id: UUID, url: URL, deletionURL: URL?, destination: String) {
        guard let index = items.firstIndex(where: { $0.id == id }) else { return }
        items[index].uploadURL   = url.absoluteString
        items[index].deletionURL = deletionURL?.absoluteString
        items[index].destination = destination.isEmpty ? nil : destination
        save()
        SpotlightIndexer.index(items[index])
    }

    /// Stores text read out of the capture, for in-app and Spotlight search.
    func attachText(id: UUID, text: String) {
        guard let index = items.firstIndex(where: { $0.id == id }) else { return }
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        items[index].searchText = trimmed
        save()
        SpotlightIndexer.index(items[index])
    }

    func remove(id: UUID) {
        items.removeAll { $0.id == id }
        save()
        SpotlightIndexer.remove(ids: [id])
    }

    func clear() {
        items.removeAll()
        save()
        SpotlightIndexer.removeAll()
    }

    /// Republishes everything — after the Spotlight preference changes, and on
    /// launch, so an index the system dropped comes back.
    func reindexSpotlight() {
        SpotlightIndexer.applyPreference(items: items)
    }

    func item(id: UUID) -> HistoryItem? { items.first { $0.id == id } }

    // MARK: - Persistence

    private func load() {
        guard FileManager.default.fileExists(atPath: storageURL.path) else { return }
        do {
            let data = try Data(contentsOf: storageURL)
            items = try JSONDecoder().decode([HistoryItem].self, from: data)
        } catch {
            print("[CaptureHistory] load error: \(error)")
            // The next capture writes this file again; keep what could not be
            // read instead of replacing the whole history with one entry.
            let backup = storageURL.deletingLastPathComponent()
                .appendingPathComponent("captureHistory-unreadable-\(Int(Date().timeIntervalSince1970)).json")
            try? FileManager.default.moveItem(at: storageURL, to: backup)
        }
    }

    /// Writes happen on this queue so a capture never waits for them: with 200
    /// entries, each inlining a JPEG thumbnail, the file runs to megabytes.
    /// Serial, so writes land in the order they were made.
    private let writer = DispatchQueue(label: "com.croc100.Reticle.history", qos: .utility)

    private func save() {
        let snapshot = items
        let url = storageURL
        writer.async {
            do {
                let data = try JSONEncoder().encode(snapshot)
                try data.write(to: url, options: .atomic)
            } catch {
                print("[CaptureHistory] save error: \(error)")
            }
        }
    }

    /// Waits for pending writes, so quitting straight after a capture — or
    /// after clearing the history — does not lose the change.
    func flush() { writer.sync {} }
}

// MARK: - Thumbnail helper

extension CaptureHistoryManager {
    /// Generate a ≤200×200 JPEG thumbnail from a CGImage.
    nonisolated static func makeThumbnail(from image: CGImage, maxSide: CGFloat = 200) -> Data? {
        let w = CGFloat(image.width); let h = CGFloat(image.height)
        let scale = min(maxSide / w, maxSide / h, 1.0)
        let tw = Int(w * scale); let th = Int(h * scale)
        guard tw > 0, th > 0,
              let ctx = CGContext(data: nil, width: tw, height: th,
                                  bitsPerComponent: 8, bytesPerRow: 0,
                                  space: CGColorSpaceCreateDeviceRGB(),
                                  bitmapInfo: CGImageAlphaInfo.premultipliedFirst.rawValue) else { return nil }
        ctx.draw(image, in: CGRect(x: 0, y: 0, width: tw, height: th))
        guard let thumb = ctx.makeImage() else { return nil }
        let nsImage = NSImage(cgImage: thumb, size: NSSize(width: tw, height: th))
        guard let tiff = nsImage.tiffRepresentation,
              let bmp = NSBitmapImageRep(data: tiff) else { return nil }
        return bmp.representation(using: .jpeg, properties: [.compressionFactor: 0.75])
    }
}
