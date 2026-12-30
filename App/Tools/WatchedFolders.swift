import AppKit
import Combine
import Defaults
import ReticleCore
import ReticleTools
import SwiftUI

/// Uploads files that arrive in the folders chosen in Settings.
@MainActor
final class WatchedFolders: ObservableObject {

    static let shared = WatchedFolders()
    private init() {}

    private var watchers: [FolderWatcher] = []
    private var queue: [URL] = []
    private var sender: Task<Void, Never>?
    private var observer: AnyCancellable?

    /// Dropping a hundred files in a folder must not open a hundred connections.
    private let simultaneousUploads = 3

    /// Starts watching and follows changes made in Settings.
    func start() {
        guard observer == nil else { return }
        observer = Defaults.publisher(
            keys: .watchedFolders, .watchedFolderTypes, .screenshotsDirectory, options: [])
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in MainActor.assumeIsolated { self?.reload() } }
        reload()
    }

    private func reload() {
        watchers.forEach { $0.stop() }
        let filter = FolderFilter(Defaults[.watchedFolderTypes])
        watchers = Defaults[.watchedFolders]
            .map { URL(fileURLWithPath: $0) }
            // Reticle saves its own captures there, and would send each one twice.
            .filter { !Self.holdsCaptures($0) }
            .map { url in
                FolderWatcher(url: url, filter: filter) { [weak self] in self?.enqueue($0) }
            }
        watchers.forEach { $0.start() }
        if watchers.isEmpty { queue = [] }
    }

    /// Whether `folder` is where captures are saved, or a folder inside it.
    static func holdsCaptures(_ folder: URL) -> Bool {
        let own = Defaults[.screenshotsDirectory].resolvingSymlinksInPath().pathComponents
        return folder.resolvingSymlinksInPath().pathComponents.starts(with: own)
    }

    private func enqueue(_ url: URL) {
        queue.append(url)
        guard sender == nil else { return }
        sender = Task {
            while !self.queue.isEmpty {
                if UploadActivityCenter.shared.activeCount < self.simultaneousUploads {
                    UploadService.shared.uploadFile(at: self.queue.removeFirst())
                } else {
                    try? await Task.sleep(nanoseconds: 300_000_000)
                }
            }
            self.sender = nil
        }
    }
}

// MARK: - Settings

struct WatchedFoldersSection: View {
    @Default(.watchedFolders) private var folders
    @Default(.watchedFolderTypes) private var types
    @State private var problem: String?

    var body: some View {
        Section("Watched Folders") {
            ForEach(folders, id: \.self) { path in
                HStack {
                    Image(systemName: "folder")
                    Text((path as NSString).abbreviatingWithTildeInPath)
                        .lineLimit(1).truncationMode(.middle)
                    Spacer()
                    Button {
                        folders.removeAll { $0 == path }
                    } label: { Image(systemName: "minus.circle") }
                        .buttonStyle(.borderless)
                        .help("Stop watching this folder")
                }
            }
            if !folders.isEmpty {
                LabeledContent("File types") {
                    TextField("png, jpg, mp4  (empty = all files)", text: $types)
                        .textFieldStyle(.roundedBorder)
                }
            }
            Button("Add Folder…") { add() }
            Text(problem ?? "New files in these folders are uploaded automatically, to the destinations in Pipeline.")
                .font(.caption)
                .foregroundStyle(problem == nil ? AnyShapeStyle(.secondary) : AnyShapeStyle(.red))
        }
    }

    private func add() {
        let panel = NSOpenPanel()
        panel.canChooseFiles = false
        panel.canChooseDirectories = true
        panel.allowsMultipleSelection = true
        panel.prompt = "Watch"
        guard panel.runModal() == .OK else { return }
        problem = nil
        for url in panel.urls {
            if WatchedFolders.holdsCaptures(url) {
                problem = "Captures are saved in \(url.lastPathComponent). Turn on an upload in Pipeline to send them."
            } else if !folders.contains(url.path) {
                folders.append(url.path)
            }
        }
    }
}
