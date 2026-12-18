import AppKit
import Foundation
import ReticleUploaders

/// Live state of every upload, so a slow link looks different from a hung one.
///
/// Uploads used to run as detached tasks with no visible state: no progress, no
/// way to cancel, and a modal alert on failure. Everything now lands here, and
/// the menu bar and the Uploads panel read it.
@MainActor
final class UploadActivityCenter: ObservableObject {

    static let shared = UploadActivityCenter()
    private init() {}

    // MARK: - Model

    enum State: Equatable {
        /// Fraction sent, or nil when the destination cannot report it.
        case uploading(Double?)
        case succeeded
        case failed
        case cancelled

        var isUploading: Bool { if case .uploading = self { return true }; return false }
    }

    struct Item: Identifiable {
        let id: UUID
        var filename: String
        var destination: String
        var byteCount: Int
        var state: State
        var startedAt: Date
        var finishedAt: Date?
        var link: URL?
        var deletionURL: URL?
        var message: String?

        var fraction: Double? { if case .uploading(let value) = state { return value }; return nil }
    }

    @Published private(set) var items: [Item] = []

    /// Cancellation handles and retry closures, kept out of `Item` so the model
    /// stays a plain value the views can diff.
    private var tasks: [UUID: Task<Void, Never>] = [:]
    private var retries: [UUID: @MainActor () -> Void] = [:]

    /// Oldest entries beyond this are dropped once they have finished.
    private let maxItems = 60

    var activeCount: Int { items.filter { $0.state.isUploading }.count }
    var hasFailures: Bool { items.contains { $0.state == .failed } }
    var latestLink: URL? { items.first { $0.state == .succeeded }?.link }

    // MARK: - Lifecycle of one upload

    func begin(filename: String, destination: String, byteCount: Int) -> UUID {
        let item = Item(
            id: UUID(),
            filename: filename,
            destination: destination,
            byteCount: byteCount,
            state: .uploading(nil),
            startedAt: .now)
        items.insert(item, at: 0)
        trim()
        return item.id
    }

    func register(task: Task<Void, Never>, for id: UUID) { tasks[id] = task }
    func register(retry: @escaping @MainActor () -> Void, for id: UUID) { retries[id] = retry }

    func update(id: UUID, fraction: Double) {
        guard let index = items.firstIndex(where: { $0.id == id }), items[index].state.isUploading else { return }
        items[index].state = .uploading(fraction)
    }

    func succeed(id: UUID, url: URL, deletionURL: URL?) {
        mutate(id) { item in
            item.state = .succeeded
            item.link = url
            item.deletionURL = deletionURL
            item.finishedAt = .now
        }
        tasks[id] = nil
    }

    func fail(id: UUID, message: String) {
        mutate(id) { item in
            item.state = .failed
            item.message = message
            item.finishedAt = .now
        }
        tasks[id] = nil
    }

    /// A problem that stopped an upload before it started — unconfigured
    /// destination, unreadable file, bad `.sxcu`.  Shown in the same list
    /// instead of a modal alert.
    func reportProblem(_ message: String, destination: String = "Reticle", filename: String = "") {
        var item = Item(
            id: UUID(),
            filename: filename,
            destination: destination,
            byteCount: 0,
            state: .failed,
            startedAt: .now)
        item.message = message
        item.finishedAt = .now
        items.insert(item, at: 0)
        trim()
    }

    // MARK: - User actions

    func cancel(id: UUID) {
        tasks[id]?.cancel()
        tasks[id] = nil
        mutate(id) { item in
            guard item.state.isUploading else { return }
            item.state = .cancelled
            item.finishedAt = .now
        }
    }

    func cancelAll() {
        for item in items where item.state.isUploading { cancel(id: item.id) }
    }

    func canRetry(_ id: UUID) -> Bool { retries[id] != nil }

    func retry(id: UUID) {
        guard let retry = retries[id] else { return }
        retries[id] = nil
        items.removeAll { $0.id == id }
        retry()
    }

    func remove(id: UUID) {
        cancel(id: id)
        retries[id] = nil
        items.removeAll { $0.id == id }
    }

    func clearFinished() {
        let finished = items.filter { !$0.state.isUploading }
        for item in finished { retries[item.id] = nil }
        items.removeAll { !$0.state.isUploading }
    }

    // MARK: - Helpers

    private func mutate(_ id: UUID, _ body: (inout Item) -> Void) {
        guard let index = items.firstIndex(where: { $0.id == id }) else { return }
        body(&items[index])
    }

    private func trim() {
        guard items.count > maxItems else { return }
        // Only finished entries are droppable; an in-flight upload keeps its row.
        var trimmed = items
        while trimmed.count > maxItems,
              let dropIndex = trimmed.lastIndex(where: { !$0.state.isUploading }) {
            retries[trimmed[dropIndex].id] = nil
            trimmed.remove(at: dropIndex)
        }
        items = trimmed
    }
}
