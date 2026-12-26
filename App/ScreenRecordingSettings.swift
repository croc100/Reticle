import AppKit
import ReticleCapture

/// Sends the user to the Screen Recording pane with Reticle already in its list.
@MainActor
enum ScreenRecordingSettings {
    static func requestAndOpen() {
        if PermissionChecker.request() { return }
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_ScreenCapture") {
            NSWorkspace.shared.open(url)
        }
    }
}
