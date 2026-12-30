import SwiftUI
import ReticleRecorder

@main
struct ReticleApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) var appDelegate
    @StateObject private var coordinator        = CaptureCoordinator.shared
    @StateObject private var recorderController = ScreenRecorderController.shared
    @StateObject private var uploads            = UploadActivityCenter.shared

    /// Holds global hotkey registrations for the app lifetime.
    private let hotkeyManager = HotkeyManager()

    init() {
        // Capture the class instances directly so long-lived singletons
        // don't retain the App struct value (which contains @StateObject wrappers).
        let coord = coordinator

        hotkeyManager.onCaptureRegion       = { coord.captureWithOverlay()          }
        hotkeyManager.onCaptureFullScreen   = { coord.captureCurrentScreen()        }
        hotkeyManager.onClipboardHistory    = { ClipboardHistoryPanel.shared.toggle() }
        hotkeyManager.onCaptureLastRegion   = { coord.captureLastRegion()           }
        hotkeyManager.onCaptureWindowPicker = { coord.captureWindowPicker()         }
        hotkeyManager.onCaptureActiveWindow  = { coord.captureActiveWindow()        }
        hotkeyManager.onWorkflow            = { id in coord.runWorkflow(profileID: id) }

        hotkeyManager.onAction              = { action in coord.run(action) }

        AutoCaptureManager.shared.captureAction = { [coord] mode in
            switch mode {
            case .activeScreen: coord.captureCurrentScreen()
            case .fullScreen:   coord.captureAllScreens()
            case .lastRegion:   coord.captureLastRegion()
            }
        }

        // Start clipboard polling immediately so history is captured from launch
        _ = ClipboardHistoryManager.shared
    }

    private var menuBarIcon: String {
        if uploads.activeCount > 0 { return "arrow.up.circle" }
        if uploads.hasFailures     { return "exclamationmark.triangle" }
        return "camera.viewfinder"
    }

    var body: some Scene {
        // MenuBarExtra keeps the app alive and puts the icon in the menu bar.
        // Without this scene a Settings-only app terminates immediately.
        MenuBarExtra {
            MenuBarMenuView(updater: appDelegate.updaterController.updater)
                .environmentObject(coordinator)
                .environmentObject(recorderController)
        } label: {
            // The icon is the only always-visible surface, so it carries state:
            // uploading, or a failure the user has not looked at yet.
            Image(systemName: menuBarIcon)
        }
        .menuBarExtraStyle(.menu)

        Settings {
            SettingsView()
        }
    }
}
