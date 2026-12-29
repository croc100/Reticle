import AppKit
import ScreenCaptureKit

/// Reticle's own floating windows that must not show up in a capture: the
/// countdown, the preview of the previous capture and the drop zone.
///
/// Windows such as Settings are not listed, since someone may want a picture of
/// them.
@MainActor
public enum HiddenWindows {

    private static var windows = NSHashTable<NSWindow>.weakObjects()

    /// Leaves `window` out of every capture for as long as it exists.
    public static func add(_ window: NSWindow) { windows.add(window) }

    /// Picks out of `candidates` the windows to leave out.
    static func matching(_ candidates: [SCWindow]) -> [SCWindow] {
        let ids = Set(windows.allObjects.filter(\.isVisible).map { CGWindowID(max(0, $0.windowNumber)) })
        return candidates.filter { ids.contains($0.windowID) }
    }
}

/// Carries ScreenCaptureKit's read-only window descriptions between actors.
struct WindowList: @unchecked Sendable {
    let windows: [SCWindow]

    func hidden() async -> WindowList {
        await MainActor.run { WindowList(windows: HiddenWindows.matching(windows)) }
    }
}

public extension SCContentFilter {
    /// A filter for all of `display` except Reticle's own floating windows.
    static func display(_ display: SCDisplay, from windows: [SCWindow]) async -> SCContentFilter {
        let hidden = await WindowList(windows: windows).hidden()
        return SCContentFilter(display: display, excludingWindows: hidden.windows)
    }
}
