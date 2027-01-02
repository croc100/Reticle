import AppKit
import CoreSpotlight
import Defaults
import ReticleCapture
import ReticleCore
import Sparkle

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {

    let updaterController = SPUStandardUpdaterController(
        startingUpdater: true, updaterDelegate: nil, userDriverDelegate: nil)

    func applicationDidFinishLaunching(_ notification: Notification) {
        // Dock 아이콘 숨김 — 메뉴바 전용 앱
        NSApp.setActivationPolicy(.accessory); VTHook.start()

        // Bring the drop zone back if it was left open.
        UploadDropPanel.shared.restoreIfNeeded()

        // Upload files that arrive in the folders chosen in Settings.
        WatchedFolders.shared.start()

        // Put Reticle in the system Services menu.
        ServicesProvider.register()

        // Republish the capture history to Spotlight — the system drops an
        // app's index on reinstall and after some OS updates.
        CaptureHistoryManager.shared.reindexSpotlight()

        // 이전 버전이 UserDefaults(평문)에 저장한 S3 시크릿·SFTP 비밀번호·커스텀 HTTP 헤더와
        // .sxcu 업로더 JSON(API 키 포함)을 키체인으로 옮김
        Secrets.migrateFromUserDefaults()
        Defaults[.customUploaders] = Secrets.migrateUploaders(Defaults[.customUploaders])

        // 첫 실행이면 온보딩, 아니면 권한 체크
        if !UserDefaults.standard.bool(forKey: "onboardingCompleted") {
            OnboardingWindowController.shared.showIfNeeded()
        } else if !PermissionChecker.isGranted {
            OnboardingWindowController.shared.showPermissionStep()
        }
    }

    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        guard ScreenRecorderController.shared.isRecording else { return .terminateNow }
        Task {
            await ScreenRecorderController.shared.finishBeforeQuitting()
            sender.reply(toApplicationShouldTerminate: true)
        }
        return .terminateLater
    }

    func applicationWillTerminate(_ notification: Notification) {
        CaptureHistoryManager.shared.flush()
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        false
    }

    // MARK: - Spotlight

    /// Opening a Reticle capture from a Spotlight result.
    ///
    /// The capture's file is the thing the user wants, so it opens in their
    /// viewer; when the capture was never saved the history panel is the only
    /// place it still exists.
    func application(
        _ application: NSApplication,
        continue userActivity: NSUserActivity,
        restorationHandler: @escaping ([any NSUserActivityRestoring]) -> Void
    ) -> Bool {
        guard userActivity.activityType == CSSearchableItemActionType,
              let identifier = userActivity.userInfo?[CSSearchableItemActivityIdentifier] as? String,
              let id = UUID(uuidString: identifier)
        else { return false }

        if let url = CaptureHistoryManager.shared.item(id: id)?.fileURL,
           FileManager.default.fileExists(atPath: url.path) {
            NSWorkspace.shared.open(url)
        } else {
            CaptureHistoryPanel.shared.makeKeyAndOrderFront(nil)
            NSApp.activate(ignoringOtherApps: true)
        }
        return true
    }
}
