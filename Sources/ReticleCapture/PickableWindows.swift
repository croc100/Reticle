import CoreGraphics
import ScreenCaptureKit

/// The windows a person can point at, topmost first.
///
/// The system keeps windows of its own on screen, some of them invisible and as
/// large as the display. Taken for a target, one of those turns a click on a
/// window into a capture of the whole screen.
public enum PickableWindows {

    /// What the choice depends on.
    struct Candidate: Equatable {
        let id: CGWindowID
        let layer: Int
        let bundleID: String?
    }

    private static let systemOwners: Set<String> = [
        "com.apple.dock", "com.apple.notificationcenterui", "com.apple.WindowManager",
        "com.apple.wallpaper.agent", "com.apple.systemuiserver", "com.apple.controlcenter",
        "com.apple.Spotlight", "com.apple.screencaptureui",
    ]

    public static func among(_ windows: [SCWindow]) -> [SCWindow] {
        // This list is documented to run from front to back; ScreenCaptureKit's is not.
        let info = CGWindowListCopyWindowInfo([.optionOnScreenOnly], kCGNullWindowID) as? [[CFString: Any]] ?? []
        let frontToBack: [CGWindowID] = info.compactMap { entry in
            guard (entry[kCGWindowAlpha] as? Double ?? 1) > 0.05 else { return nil }
            return entry[kCGWindowNumber] as? CGWindowID
        }
        let candidates = windows.map {
            Candidate(id: $0.windowID, layer: $0.windowLayer,
                      bundleID: $0.owningApplication?.bundleIdentifier)
        }
        let byID = Dictionary(windows.map { ($0.windowID, $0) }, uniquingKeysWith: { first, _ in first })
        return order(candidates, frontToBack: frontToBack).compactMap { byID[$0] }
    }

    static func order(_ candidates: [Candidate], frontToBack: [CGWindowID]) -> [CGWindowID] {
        let usable = Set(candidates.filter { candidate in
            guard candidate.layer >= 0, let owner = candidate.bundleID, !owner.isEmpty else { return false }
            return !systemOwners.contains(owner)
        }.map(\.id))
        return frontToBack.filter(usable.contains)
    }
}
