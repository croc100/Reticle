import AppKit
import SwiftUI
import UserNotifications
import Defaults
import ReticleRecorder
import ReticleCore
import ReticleTools

/// Coordinates the screen recording UI: region picker → recording → stop → pipeline.
@MainActor
final class ScreenRecorderController: ObservableObject {

    // MARK: - Published state

    /// Shared instance, so App Intents drive the same recorder as the menu bar.
    static let shared = ScreenRecorderController()

    @Published var isRecording = false
    /// Most recent finished recording, for callers that need the file.
    @Published private(set) var lastOutputURL: URL?
    @Published var elapsedSeconds = 0

    // MARK: - Private

    private let recorder = ScreenRecorder()
    /// True between the request and the first frame, so a second click in that
    /// window does not start another one.
    private var isStarting = false
    private var statusItem: NSStatusItem?
    private var frame: RecordingFrame?
    private var observationTask: Task<Void, Never>?

    // MARK: - Actions

    private init() {
        recorder.onEndedByItself = { [weak self] result in
            guard let self else { return }
            self.isRecording = false
            self.removeStatusItem()
            switch result {
            case .success(let url):   Task { await self.handleFinished(url: url) }
            case .failure(let error): self.showError(error)
            }
        }
    }

    /// Records the display the pointer is on.
    func startInteractive() {
        Task { await self.beginRecording(captureRect: nil) }
    }

    /// Records `rect`, in AppKit screen coordinates.
    func startRegion(_ rect: CGRect) {
        Task { await self.beginRecording(captureRect: rect) }
    }

    /// Stops the active recording, encodes, and runs the after-capture pipeline.
    func stop() {
        Task {
            // In here, so that two clicks in a row cannot both get past it.
            guard !recorder.isEncoding else { return }
            do {
                let url = try await recorder.stop()
                isRecording = false
                removeStatusItem()
                await handleFinished(url: url)
            } catch {
                isRecording = false
                removeStatusItem()
                showError(error)
            }
        }
    }

    /// Finishes the recording before Reticle quits: a movie that is not closed
    /// properly cannot be played.
    func finishBeforeQuitting() async {
        guard isRecording, let url = try? await recorder.stop() else { return }
        isRecording = false
        removeStatusItem()
        await addToHistory(url)
    }

    func cancel() {
        guard !recorder.isEncoding else { return }
        recorder.cancel()
        isRecording = false
        removeStatusItem()
    }

    // MARK: - Private: begin

    private func beginRecording(captureRect: CGRect?) async {
        guard !isRecording, !isStarting else { return }
        isStarting = true
        defer { isStarting = false }
        lastOutputURL = nil

        // Choose output directory and format from user settings
        let format = RecordingFormat(rawValue: Defaults[.recordingFormatRaw]) ?? .mp4
        let dir = Defaults[.screenshotsDirectory]
        createDirectoryIfNeeded(dir)

        let filename = "\(formattedTimestamp())_recording.\(format.fileExtension)"
        let outputURL = dir.appendingPathComponent(filename)

        let config = RecordingConfig(
            captureRect: captureRect,
            fps: Defaults[.recordingFPS],
            format: format,
            sound: RecordingSound(rawValue: Defaults[.recordingSound]) ?? .none,
            outputURL: outputURL
        )

        if let captureRect { frame = RecordingFrame(around: captureRect) }
        do {
            try await recorder.start(config: config)
            isRecording = true
            elapsedSeconds = 0
            showStatusItem()
            observeElapsed()
        } catch {
            removeFrame()
            showError(error)
        }
    }

    // MARK: - Private: after recording

    private func handleFinished(url: URL) async {
        lastOutputURL = url

        // The upload puts its link on the clipboard and adds the history entry.
        let uploads = Defaults[.recordingUpload]
        if uploads {
            UploadService.shared.uploadFile(at: url)
        } else {
            await addToHistory(url)
        }

        if Defaults[.recordingCopyPathToClipboard], !uploads {
            NSPasteboard.general.clearContents()
            NSPasteboard.general.setString(url.path, forType: .string)
        }

        // Desktop notification (UNUserNotificationCenter — required on macOS 14+)
        if Defaults[.recordingShowNotification] {
            let center = UNUserNotificationCenter.current()
            // Request permission if not yet granted (silent no-op if already decided)
            let _ = try? await center.requestAuthorization(options: [.alert, .sound])
            let content = UNMutableNotificationContent()
            content.title = "Recording saved"
            content.body = url.lastPathComponent
            let request = UNNotificationRequest(
                identifier: UUID().uuidString,
                content: content,
                trigger: nil  // deliver immediately
            )
            try? await center.add(request)
        }

        // Open in Finder
        if Defaults[.recordingRevealInFinder] {
            NSWorkspace.shared.activateFileViewerSelecting([url])
        }
    }

    private func addToHistory(_ url: URL) async {
        let frame = try? await VideoTools.firstFrame(of: url)
        // Quitting while a recording is being saved asks for the same entry twice.
        guard !CaptureHistoryManager.shared.items.contains(where: { $0.filePath == url.path }) else { return }
        CaptureHistoryManager.shared.add(HistoryItem(
            filePath: url.path,
            sourceRect: .zero,
            scaleFactor: 1,
            widthPx: frame?.width ?? 0,
            heightPx: frame?.height ?? 0,
            thumbnailData: frame.flatMap { CaptureHistoryManager.makeThumbnail(from: $0) },
            title: url.lastPathComponent))
    }

    /// Starts recording, or stops the recording in progress. For the hotkeys.
    func toggle(start: () -> Void) {
        if isRecording { stop() } else { start() }
    }

    // MARK: - Status item (recording indicator in menu bar)

    private func showStatusItem() {
        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        item.button?.title = "⏺ 0:00"
        item.button?.action = #selector(statusItemClicked)
        item.button?.target = self

        let menu = NSMenu()
        menu.addItem(withTitle: "Stop Recording", action: #selector(stopFromMenu), keyEquivalent: "")
            .target = self
        menu.addItem(withTitle: "Cancel", action: #selector(cancelFromMenu), keyEquivalent: "")
            .target = self
        item.menu = menu

        statusItem = item
    }

    private func removeFrame() {
        frame?.close()
        frame = nil
    }

    private func removeStatusItem() {
        removeFrame()
        if let item = statusItem {
            NSStatusBar.system.removeStatusItem(item)
            statusItem = nil
        }
        observationTask?.cancel()
    }

    @objc private func statusItemClicked() {
        statusItem?.menu?.popUp(
            positioning: nil,
            at: NSPoint(x: 0, y: statusItem?.button?.bounds.height ?? 0),
            in: statusItem?.button
        )
    }

    @objc private func stopFromMenu()   { stop()   }
    @objc private func cancelFromMenu() { cancel() }

    // MARK: - Elapsed timer

    private func observeElapsed() {
        observationTask?.cancel()
        observationTask = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(1))
                guard let self else { return }
                if self.recorder.isEncoding {
                    self.statusItem?.button?.title = "Saving…"
                    continue
                }
                self.elapsedSeconds = self.recorder.elapsedSeconds
                let m = self.elapsedSeconds / 60
                let s = self.elapsedSeconds % 60
                self.statusItem?.button?.title = String(format: "⏺ %d:%02d", m, s)
            }
        }
    }

    // MARK: - Helpers

    private func formattedTimestamp() -> String {
        let df = DateFormatter()
        df.locale = Locale(identifier: "en_US_POSIX")
        df.dateFormat = "yyyy-MM-dd_HHmmss"
        return df.string(from: Date())
    }

    private func createDirectoryIfNeeded(_ url: URL) {
        try? FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
    }

    private func showError(_ error: Error) {
        let alert = NSAlert()
        alert.messageText = "Recording failed"
        alert.informativeText = error.localizedDescription
        alert.alertStyle = .warning
        // A menu bar app is not frontmost, so the alert could open unseen.
        NSApp.activate(ignoringOtherApps: true)
        alert.runModal()
    }
}
