import AppKit

/// Quits and reopens Reticle.
///
/// macOS applies a newly granted Screen Recording permission only to processes
/// started after the grant, so "relaunch" is the step that finishes the permission flow.
@MainActor
enum AppRelauncher {
    static func relaunch() {
        let bundleURL = Bundle.main.bundleURL
        // A bare `swift run` binary is not an .app bundle; there is nothing to reopen.
        guard bundleURL.pathExtension == "app" else {
            NSApp.terminate(nil)
            return
        }
        let config = NSWorkspace.OpenConfiguration()
        config.createsNewApplicationInstance = true
        NSWorkspace.shared.openApplication(at: bundleURL, configuration: config) { _, _ in
            DispatchQueue.main.async { NSApp.terminate(nil) }
        }
    }
}
