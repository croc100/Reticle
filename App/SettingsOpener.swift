import AppKit
import SwiftUI

/// Opens Settings from the menu bar.
///
/// `showSettingsWindow:` does nothing from macOS 14 on, and SwiftUI's
/// replacements need a window that a menu bar app does not have.  The app's own
/// Settings… menu item still works, so that goes first; if no window comes up,
/// the same view is shown in a window of ours.
@MainActor
enum SettingsOpener {

    private static var ownWindow: NSWindow?

    static func open() {
        NSApp.activate(ignoringOtherApps: true)
        if let ownWindow {
            ownWindow.makeKeyAndOrderFront(nil)
            return
        }

        let before = Set(visibleWindows().map(ObjectIdentifier.init))
        if let window = sceneWindow() {
            window.makeKeyAndOrderFront(nil)
            return
        }
        performMenuItem()
        Task { @MainActor in
            try? await Task.sleep(nanoseconds: 300_000_000)
            let opened = visibleWindows().contains { !before.contains(ObjectIdentifier($0)) }
            if !opened { showOwnWindow() }
        }
    }

    /// The Settings scene's window, when it is already open.
    private static func sceneWindow() -> NSWindow? {
        visibleWindows().first { $0.identifier?.rawValue.contains("Settings") == true }
    }

    /// Titled only: panels, overlays and status items come and go on their own.
    private static func visibleWindows() -> [NSWindow] {
        NSApp.windows.filter { $0.isVisible && $0.styleMask.contains(.titled) }
    }

    private static func performMenuItem() {
        guard let menu = NSApp.mainMenu?.items.first?.submenu,
              let index = menu.items.firstIndex(where: {
                  $0.keyEquivalent == "," && $0.keyEquivalentModifierMask == .command
              })
        else { return }
        menu.performActionForItem(at: index)
    }

    private static func showOwnWindow() {
        let window = NSWindow(contentViewController: NSHostingController(rootView: SettingsView()))
        window.title = "Reticle Settings"
        window.styleMask = [.titled, .closable, .miniaturizable]
        window.isReleasedWhenClosed = false
        window.center()
        window.makeKeyAndOrderFront(nil)
        ownWindow = window
    }
}
