import CoreGraphics
import Foundation
import ScreenCaptureKit

/// Checks and triggers the macOS Screen Recording permission dialog.
public enum PermissionChecker {
    /// Whether this process may record the screen. Never shows a system dialog, so it
    /// is safe to poll. A grant made while the app runs may only show after a relaunch.
    public static var isGranted: Bool { CGPreflightScreenCaptureAccess() }

    /// Asks macOS for access. This is what adds the app to the Screen Recording list in
    /// System Settings; opening the pane alone leaves the user with nothing to turn on.
    /// macOS shows its dialog only the first time.
    @discardableResult
    public static func request() -> Bool { CGRequestScreenCaptureAccess() }

    /// Returns true if the user has granted screen recording permission.
    ///
    /// The first call to `SCShareableContent.current` presents the system permission
    /// dialog. Subsequent calls return the cached decision until the app is restarted
    /// after the user changes the setting in System Settings → Privacy → Screen Recording.
    public static func hasPermission() async -> Bool {
        do {
            _ = try await SCShareableContent.current
            return true
        } catch {
            return false
        }
    }
}
