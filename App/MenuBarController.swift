import SwiftUI
import Sparkle
import Defaults
import HotKey
import ReticleCore
import ReticleRecorder

/// SwiftUI content for the MenuBarExtra dropdown.
struct MenuBarMenuView: View {
    @EnvironmentObject var coordinator: CaptureCoordinator
    @EnvironmentObject var recorderController: ScreenRecorderController
    let updater: SPUUpdater
    @Default(.savedRegions)    var savedRegions
    @Default(.lastCaptureRect) var lastCaptureRect
    @Default(.workflowProfiles) var workflowProfiles
    @Default(.regionHotkeyKeyCode)    var regionCode
    @Default(.regionHotkeyMods)       var regionMods
    @Default(.fullscreenHotkeyKeyCode) var fullCode
    @Default(.fullscreenHotkeyMods)   var fullMods
    @Default(.activeWindowHotkeyKeyCode) var activeWinCode
    @Default(.activeWindowHotkeyMods)    var activeWinMods
    @ObservedObject private var autoCapture = AutoCaptureManager.shared
    @Default(.dropZoneVisible) var dropZoneVisible
    @Default(.clipboardHistoryEnabled) var clipboardHistoryEnabled
    @ObservedObject private var uploads = UploadActivityCenter.shared

    /// "Uploads…" gains a live count while anything is in flight.
    private var uploadsLabel: String {
        let active = uploads.activeCount
        return active > 0 ? "Uploads…  (\(active) in progress)" : "Uploads…"
    }

    var body: some View {
        // MARK: Screenshot section
        Button(hotkeyLabel("Capture Region", keyCode: regionCode, mods: regionMods)) {
            coordinator.captureWithOverlay()
        }
        Button(hotkeyLabel("Capture Current Screen", keyCode: fullCode, mods: fullMods)) {
            coordinator.captureCurrentScreen()
        }

        if NSScreen.screens.count > 1 {
            Button("Capture All Screens") { coordinator.captureAllScreens() }
        }

        // Per-monitor capture submenu (populated from connected NSScreens)
        Menu("Capture Screen") {
            ForEach(Array(NSScreen.screens.enumerated()), id: \.offset) { idx, screen in
                let displayID = screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")]
                    as? CGDirectDisplayID ?? CGMainDisplayID()
                let isMain = screen == NSScreen.main
                Button("\(isMain ? "Main Screen" : "Screen \(idx + 1)")  —  \(Int(screen.frame.width))×\(Int(screen.frame.height))") {
                    coordinator.captureDisplay(displayID: displayID)
                }
            }
        }

        Button(hotkeyLabel("Capture Active Window", keyCode: activeWinCode, mods: activeWinMods)) {
            coordinator.captureActiveWindow()
        }
        Button("Capture Window…")            { coordinator.captureWindowPicker() }
        Button("Scroll Capture…")            { coordinator.captureScroll() }

        Button("Repeat Last Region") { coordinator.captureLastRegion() }
            .disabled(lastCaptureRect == nil)

        // MARK: Recording section
        Divider()

        if recorderController.isRecording {
            let m = recorderController.elapsedSeconds / 60
            let s = recorderController.elapsedSeconds % 60
            Button("⏹ Stop Recording  \(String(format: "%d:%02d", m, s))") {
                recorderController.stop()
            }
        } else {
            Button("Record Region…") { coordinator.recordRegion() }
            Button("Record Screen")  { recorderController.startInteractive() }
        }

        // MARK: Saved regions / workflows
        if !savedRegions.isEmpty {
            Divider()
            Menu("Saved Regions") {
                ForEach(savedRegions) { region in
                    Button(region.name) { coordinator.captureSavedRegion(id: region.id) }
                }
            }
        }

        let enabledWorkflows = workflowProfiles.filter { $0.enabled }
        if !enabledWorkflows.isEmpty {
            Divider()
            Menu("Workflows") {
                ForEach(enabledWorkflows) { profile in
                    Button(workflowLabel(profile)) {
                        coordinator.runWorkflow(profileID: profile.id)
                    }
                }
            }
        }

        Divider()

        Button("Open for Editing…") { coordinator.openForEditing() }
        Button("Capture Text…") { coordinator.captureText() }
        Button("Color Picker") { ColorPicker.pick() }

        Menu("Upload") {
            Button("Upload File…")         { UploadService.shared.promptForFileUpload() }
            Button("Upload from Clipboard") { UploadService.shared.uploadClipboard() }
            Divider()
            Button(uploadsLabel) { UploadActivityPanel.shared.toggle() }
            if let link = uploads.latestLink {
                Button("Copy Last Link") {
                    NSPasteboard.general.clearContents()
                    NSPasteboard.general.setString(UploadService.format(link), forType: .string)
                }
            }
            Divider()
            Button(dropZoneVisible ? "Hide Drop Zone" : "Show Drop Zone") {
                UploadDropPanel.shared.toggle()
            }
        }

        Menu("QR Code") {
            Button("Generate from Clipboard…") { QRCodePanel.shared.showGenerator() }
            Button("Scan Region…")             { coordinator.scanQRCode() }
        }

        Menu("Tools") {
            Button("Combine Images…")   { ToolWindow.combine.show() }
            Button("Split Image…")      { ToolWindow.split.show() }
            Button("Cut Out…")          { ToolWindow.cut.show() }
            Button("Beautify Image…")   { ToolWindow.beautify.show() }
            Divider()
            Button("Convert Video…")    { ToolWindow.convert.show() }
            Button("Video Thumbnails…") { ToolWindow.sheet.show() }
            Divider()
            Button("File Checksum…")    { ToolWindow.checksum.show() }
        }

        Button(autoCapture.isRunning ? "Stop Auto Capture" : "Start Auto Capture") {
            autoCapture.toggle()
        }

        Divider()

        Button("Capture History…") { CaptureHistoryPanel.shared.toggle() }
        Button(clipboardHistoryEnabled ? "Clipboard History    ⌘⇧V" : "Clipboard History") { ClipboardHistoryPanel.shared.toggle() }

        Divider()

        Button("Settings…") {
            // The menu has to dismiss before a window can come to the front.
            DispatchQueue.main.async { SettingsOpener.open() }
        }
        .keyboardShortcut(",", modifiers: .command)

        Button("Check for Updates…") { updater.checkForUpdates() }
            .disabled(!updater.canCheckForUpdates)

        Divider()

        Button("Quit Reticle") { NSApplication.shared.terminate(nil) }
            .keyboardShortcut("q")
    }

    // MARK: - Helpers

    /// Builds a menu label like "Capture Region      ⌘⇧2" using live Defaults values.
    private func hotkeyLabel(_ title: String, keyCode: UInt32, mods: UInt32) -> String {
        guard HotkeyRules.isAssigned(keyCode: keyCode, modifiers: mods),
              let key = Key(carbonKeyCode: keyCode) else { return title }
        let shortcut = CarbonModifiers.symbol(mods) + key.displayName.uppercased()
        return title.padding(toLength: max(title.count, 24), withPad: " ", startingAt: 0) + shortcut
    }

    private func workflowLabel(_ profile: StoredWorkflowProfile) -> String {
        guard HotkeyRules.isAssigned(keyCode: profile.keyCode, modifiers: profile.modifiers),
              let key = Key(carbonKeyCode: profile.keyCode) else {
            return profile.name
        }
        let mods = CarbonModifiers.symbol(profile.modifiers)
        return "\(profile.name)  \(mods)\(key.displayName.uppercased())"
    }
}
