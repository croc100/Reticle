import AppKit
import ApplicationServices
import ReticleCapture

/// Sends the user to the Screen Recording pane with Reticle already in its list.
@MainActor
enum ScreenRecordingSettings {
    static func requestAndOpen() {
        guard !PermissionChecker.isGranted else { return }
        StaleGrant.clear("ScreenCapture")
        if PermissionChecker.request() { return }
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_ScreenCapture") {
            NSWorkspace.shared.open(url)
        }
    }
}

/// Sends the user to the Accessibility pane with Reticle already in its list.
@MainActor
enum AccessibilitySettings {
    static func requestAndOpen() {
        guard !AXIsProcessTrusted() else { return }
        StaleGrant.clear("Accessibility")
        // Asking is what puts Reticle in the list.
        _ = AXIsProcessTrustedWithOptions(["AXTrustedCheckOptionPrompt": true] as CFDictionary)
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility") {
            NSWorkspace.shared.open(url)
        }
    }
}

/// Removes a permission macOS still lists for an earlier build of Reticle.
///
/// A grant belongs to a signature. Builds up to 0.6.0 each had their own, so after an
/// update the list showed Reticle turned on while macOS refused it, and turning it off
/// and on again changed nothing. Only removing the entry helps.
@MainActor
private enum StaleGrant {
    private static var cleared: Set<String> = []

    /// Once per launch: a grant made while the app runs may only show after a relaunch,
    /// and clearing again would take that one away.
    static func clear(_ service: String) {
        guard let bundleID = Bundle.main.bundleIdentifier,
              cleared.insert(service).inserted else { return }
        let reset = Process()
        reset.executableURL = URL(fileURLWithPath: "/usr/bin/tccutil")
        reset.arguments = ["reset", service, bundleID]
        do {
            try reset.run()
            reset.waitUntilExit()
        } catch {
            NSLog("Could not clear the old %@ permission: %@", service, error.localizedDescription)
        }
    }
}
