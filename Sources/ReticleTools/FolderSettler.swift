import Foundation

/// Decides which files in a watched folder are new and completely written.
///
/// A file being copied or downloaded appears long before it is finished, so one
/// only counts once its size and date held still between two looks.
struct FolderSettler {

    struct Stamp: Equatable {
        var size: Int
        var modified: Date
    }

    private var known: Set<String>
    private var pending: [String: Stamp] = [:]

    /// Files that are there at the start are not new.
    init(existing: some Sequence<String>) {
        known = Set(existing)
    }

    var isWaiting: Bool { !pending.isEmpty }

    /// Takes the folder's current contents and returns the files that are ready.
    mutating func scan(_ files: [String: Stamp]) -> [String] {
        // A name that went away counts as new if it comes back.
        known.formIntersection(files.keys)

        var ready: [String] = []
        var waiting: [String: Stamp] = [:]
        for (name, stamp) in files where !known.contains(name) {
            if stamp.size > 0, pending[name] == stamp {
                ready.append(name)
                known.insert(name)
            } else {
                waiting[name] = stamp
            }
        }
        pending = waiting
        return ready.sorted()
    }
}

/// Which files a watched folder reacts to.
public struct FolderFilter: Equatable, Sendable {

    /// Names browsers and copy tools use until a file is finished.
    private static let unfinished: Set<String> = ["crdownload", "download", "part", "partial", "tmp", "opdownload"]

    private let extensions: Set<String>

    /// `list` is something like "png, jpg"; empty means every file.
    public init(_ list: String = "") {
        extensions = Set(list.lowercased()
            .split { ",; ".contains($0) }
            .map { $0.trimmingCharacters(in: CharacterSet(charactersIn: "*.")) }
            .filter { !$0.isEmpty })
    }

    public func accepts(_ name: String) -> Bool {
        let ext = (name as NSString).pathExtension.lowercased()
        guard !name.hasPrefix("."), !Self.unfinished.contains(ext) else { return false }
        return extensions.isEmpty || extensions.contains(ext)
    }
}
