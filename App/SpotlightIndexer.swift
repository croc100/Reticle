import CoreServices
import CoreSpotlight
import Defaults
import Foundation
import ReticleCore
import UniformTypeIdentifiers

/// Publishes capture history to Spotlight.
///
/// This is the one thing a Windows tool cannot copy: macOS already has a system
/// index, so a capture plus the text read out of it becomes findable from
/// anywhere — "that error message from last year" instead of scrolling a folder
/// of timestamped PNGs.
@MainActor
enum SpotlightIndexer {

    /// Namespace for Reticle's items, so the whole set can be dropped at once.
    static let domainIdentifier = "io.reticle.app.captures"

    private static var isEnabled: Bool { Defaults[.spotlightIndexingEnabled] }

    private static var index: CSSearchableIndex { .default() }

    // MARK: - Publishing

    static func index(_ item: HistoryItem) {
        guard isEnabled else { return }
        index.indexSearchableItems([searchableItem(for: item)]) { error in
            if let error { log("index failed: \(error.localizedDescription)") }
        }
    }

    static func index(_ items: [HistoryItem]) {
        guard isEnabled, !items.isEmpty else { return }
        index.indexSearchableItems(items.map(searchableItem(for:))) { error in
            if let error { log("bulk index failed: \(error.localizedDescription)") }
        }
    }

    static func remove(ids: [UUID]) {
        guard !ids.isEmpty else { return }
        index.deleteSearchableItems(withIdentifiers: ids.map(\.uuidString)) { error in
            if let error { log("delete failed: \(error.localizedDescription)") }
        }
    }

    /// Drops every Reticle item — used when indexing is switched off and when
    /// rebuilding from scratch.
    static func removeAll(then completion: (@Sendable () -> Void)? = nil) {
        index.deleteSearchableItems(withDomainIdentifiers: [domainIdentifier]) { error in
            if let error { log("delete-all failed: \(error.localizedDescription)") }
            completion?()
        }
    }

    /// Clears the domain and republishes the current history.
    static func rebuild(from items: [HistoryItem]) {
        guard isEnabled else {
            removeAll()
            return
        }
        let snapshot = items
        removeAll {
            Task { @MainActor in index(snapshot) }
        }
    }

    /// Called when the preference changes, so turning it off actually withdraws
    /// the captures rather than just stopping new ones.
    static func applyPreference(items: [HistoryItem]) {
        isEnabled ? rebuild(from: items) : removeAll()
    }

    // MARK: - Item construction

    private static func searchableItem(for item: HistoryItem) -> CSSearchableItem {
        let attributes = CSSearchableItemAttributeSet(contentType: UTType.image)
        attributes.title = title(for: item)
        attributes.contentCreationDate = item.capturedAt
        attributes.thumbnailData = item.thumbnailData
        attributes.pixelWidth  = NSNumber(value: item.widthPx)
        attributes.pixelHeight = NSNumber(value: item.heightPx)
        attributes.contentURL = item.fileURL
        attributes.contentDescription = description(for: item)

        // The OCR text is what makes the index worth having.
        if let text = item.searchText, !text.isEmpty {
            attributes.textContent = text
        }

        var keywords = ["Reticle", "screenshot"]
        if let destination = item.destination { keywords.append(destination) }
        attributes.keywords = keywords

        return CSSearchableItem(
            uniqueIdentifier: item.id.uuidString,
            domainIdentifier: domainIdentifier,
            attributeSet: attributes)
    }

    private static func title(for item: HistoryItem) -> String {
        if !item.title.isEmpty { return item.title }
        if let name = item.fileURL?.lastPathComponent { return name }
        return "Screenshot \(item.capturedAt.formatted(date: .abbreviated, time: .shortened))"
    }

    private static func description(for item: HistoryItem) -> String {
        var parts = ["\(item.widthPx) × \(item.heightPx)"]
        if let destination = item.destination { parts.append("uploaded to \(destination)") }
        if let link = item.uploadURL { parts.append(link) }
        return parts.joined(separator: " · ")
    }

    /// nonisolated so the index's completion handlers, which run off the main
    /// actor, can report failures without hopping back.
    nonisolated private static func log(_ message: String) {
        NSLog("[Reticle][Spotlight] %@", message)
    }
}
