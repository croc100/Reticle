import Foundation

/// Reports files that arrive in a folder, without looking inside its subfolders.
///
/// The system says when the folder changes, so an idle folder costs nothing. It
/// is only looked at repeatedly while a new file is still being written.
@MainActor
public final class FolderWatcher {

    public let url: URL
    private let filter: FolderFilter
    private let onFile: @MainActor (URL) -> Void

    private var settler: FolderSettler?
    private var source: DispatchSourceFileSystemObject?
    private var settling: Task<Void, Never>?
    private var retry: Task<Void, Never>?

    public init(url: URL, filter: FolderFilter, onFile: @escaping @MainActor (URL) -> Void) {
        self.url = url
        self.filter = filter
        self.onFile = onFile
    }

    public func start() {
        guard source == nil else { return }
        let descriptor = open(url.path, O_EVTONLY)
        guard descriptor >= 0, let files = contents() else {
            if descriptor >= 0 { close(descriptor) }
            waitForFolder()
            return
        }
        settler = FolderSettler(existing: files.keys)

        let created = DispatchSource.makeFileSystemObjectSource(
            fileDescriptor: descriptor, eventMask: [.write, .delete, .rename, .revoke], queue: .main)
        created.setEventHandler { [weak self] in
            MainActor.assumeIsolated { self?.folderChanged() }
        }
        created.setCancelHandler { close(descriptor) }
        source = created
        created.resume()
    }

    public func stop() {
        source?.cancel()
        source = nil
        settling?.cancel()
        settling = nil
        retry?.cancel()
        retry = nil
        settler = nil
    }

    // MARK: - Changes

    private func folderChanged() {
        let event = source?.data ?? []
        if !event.isDisjoint(with: [.delete, .rename, .revoke]) {
            // The folder itself went away, for example with its disk.
            stop()
            waitForFolder()
            return
        }
        look()
    }

    private func look() {
        guard let files = contents(), var current = settler else { return }
        let ready = current.scan(files)
        settler = current
        for name in ready { onFile(url.appendingPathComponent(name)) }
        if current.isWaiting { settle() }
    }

    private func settle() {
        guard settling == nil else { return }
        settling = Task { [weak self] in
            var looks = 0
            while !Task.isCancelled {
                // Slow down for something that never finishes.
                try? await Task.sleep(nanoseconds: looks < 60 ? 1_000_000_000 : 10_000_000_000)
                guard !Task.isCancelled, let self else { return }
                looks += 1
                self.look()
                if self.settler?.isWaiting != true {
                    self.settling = nil
                    return
                }
            }
        }
    }

    private func waitForFolder() {
        guard retry == nil else { return }
        retry = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(nanoseconds: 15_000_000_000)
                guard !Task.isCancelled, let self else { return }
                if FileManager.default.fileExists(atPath: self.url.path) {
                    self.retry = nil
                    self.start()
                    return
                }
            }
        }
    }

    private func contents() -> [String: FolderSettler.Stamp]? {
        let keys: Set<URLResourceKey> = [.isRegularFileKey, .fileSizeKey, .contentModificationDateKey]
        guard let urls = try? FileManager.default.contentsOfDirectory(
            at: url, includingPropertiesForKeys: Array(keys), options: [.skipsHiddenFiles])
        else { return nil }
        var files: [String: FolderSettler.Stamp] = [:]
        for file in urls where filter.accepts(file.lastPathComponent) {
            guard let values = try? file.resourceValues(forKeys: keys), values.isRegularFile == true else { continue }
            files[file.lastPathComponent] = FolderSettler.Stamp(
                size: values.fileSize ?? 0, modified: values.contentModificationDate ?? .distantPast)
        }
        return files
    }
}
