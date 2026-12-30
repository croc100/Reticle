import AppKit
import HotKey
import Defaults
import ReticleCore

/// Registers and manages global hotkeys.
@MainActor
final class HotkeyManager {

    // MARK: Actions (injected by ReticleApp)

    var onCaptureRegion: (() -> Void)?
    var onCaptureFullScreen: (() -> Void)?
    var onClipboardHistory: (() -> Void)?
    var onCaptureLastRegion: (() -> Void)?
    var onCaptureWindowPicker: (() -> Void)?
    var onCaptureActiveWindow: (() -> Void)?
    /// Called when a workflow profile hotkey fires; receives the profile ID.
    var onWorkflow: ((UUID) -> Void)?
    var onAction: ((HotkeyAction) -> Void)?

    // MARK: Private

    private var regionHotKey: HotKey?
    private var fullscreenHotKey: HotKey?
    private var clipboardHotKey: HotKey?
    private var lastRegionHotKey: HotKey?
    private var windowPickerHotKey: HotKey?
    private var activeWindowHotKey: HotKey?
    private var workflowHotKeys: [UUID: HotKey] = [:]
    private var actionHotKeys: [HotKey] = []
    private var observations: [Defaults.Observation] = []
    /// While a shortcut is being recorded in Settings, no hotkey may run.
    private var isSuspended = false
    private var recordingObserver: NSObjectProtocol?

    // MARK: Init

    init() {
        registerAll()
        observeChanges()
        recordingObserver = NotificationCenter.default.addObserver(
            forName: .hotkeyRecordingChanged, object: nil, queue: .main
        ) { [weak self] note in
            let isRecording = note.object as? Bool ?? false
            MainActor.assumeIsolated { self?.suspend(isRecording) }
        }
    }

    private func suspend(_ suspended: Bool) {
        isSuspended = suspended
        let main = [regionHotKey, fullscreenHotKey, clipboardHotKey, lastRegionHotKey,
                    windowPickerHotKey, activeWindowHotKey].compactMap { $0 }
        for hotKey in main + Array(workflowHotKeys.values) + actionHotKeys { hotKey.isPaused = suspended }
    }

    // MARK: - Registration

    func registerAll() {
        regionHotKey = makeHotKey(
            keyCode: Defaults[.regionHotkeyKeyCode],
            modifiers: Defaults[.regionHotkeyMods]
        ) { [weak self] in self?.onCaptureRegion?() }

        fullscreenHotKey = makeHotKey(
            keyCode: Defaults[.fullscreenHotkeyKeyCode],
            modifiers: Defaults[.fullscreenHotkeyMods]
        ) { [weak self] in self?.onCaptureFullScreen?() }

        registerClipboardHotKey()

        lastRegionHotKey = makeHotKey(
            keyCode: Defaults[.lastRegionHotkeyKeyCode],
            modifiers: Defaults[.lastRegionHotkeyMods]
        ) { [weak self] in self?.onCaptureLastRegion?() }

        windowPickerHotKey = makeHotKey(
            keyCode: Defaults[.windowPickerHotkeyKeyCode],
            modifiers: Defaults[.windowPickerHotkeyMods]
        ) { [weak self] in self?.onCaptureWindowPicker?() }

        activeWindowHotKey = makeHotKey(
            keyCode: Defaults[.activeWindowHotkeyKeyCode],
            modifiers: Defaults[.activeWindowHotkeyMods]
        ) { [weak self] in self?.onCaptureActiveWindow?() }

        registerWorkflowHotKeys()
        registerActionHotKeys()
    }

    private func registerActionHotKeys() {
        actionHotKeys = []
        let stored = Defaults[.actionHotkeys]
        actionHotKeys = HotkeyAction.allCases.compactMap { action in
            guard let hotkey = stored[action.rawValue] else { return nil }
            return makeHotKey(keyCode: hotkey.keyCode, modifiers: hotkey.modifiers) { [weak self] in
                self?.onAction?(action)
            }
        }
    }

    /// ⌘⇧V, fixed.  Only taken while clipboard history is on: other apps use it
    /// for "paste and match style", which a registered hotkey blocks everywhere.
    private func registerClipboardHotKey() {
        // Let go of the old one first. Registering the same keys twice fails, and
        // releasing the old one afterwards would leave none.
        clipboardHotKey = nil
        guard Defaults[.clipboardHistoryEnabled] else { return }
        // 768 = Carbon cmdKey|shiftKey
        clipboardHotKey = makeHotKey(keyCode: 9, modifiers: 768) { [weak self] in
            self?.onClipboardHistory?()
        }
    }

    func registerWorkflowHotKeys() {
        workflowHotKeys.removeAll()
        for profile in Defaults[.workflowProfiles] where profile.enabled
            && HotkeyRules.isAssigned(keyCode: profile.keyCode, modifiers: profile.modifiers) {
            let id = profile.id
            if let hk = makeHotKey(keyCode: profile.keyCode, modifiers: profile.modifiers,
                                   handler: { [weak self] in self?.onWorkflow?(id) }) {
                workflowHotKeys[id] = hk
            }
        }
    }

    // MARK: - Observe Defaults changes

    private func observeChanges() {
        observations = [
            Defaults.observe(keys: .regionHotkeyKeyCode, .regionHotkeyMods) { [weak self] in
                self?.regionHotKey = self?.makeHotKey(
                    keyCode: Defaults[.regionHotkeyKeyCode],
                    modifiers: Defaults[.regionHotkeyMods]
                ) { [weak self] in self?.onCaptureRegion?() }
            },
            Defaults.observe(keys: .fullscreenHotkeyKeyCode, .fullscreenHotkeyMods) { [weak self] in
                self?.fullscreenHotKey = self?.makeHotKey(
                    keyCode: Defaults[.fullscreenHotkeyKeyCode],
                    modifiers: Defaults[.fullscreenHotkeyMods]
                ) { [weak self] in self?.onCaptureFullScreen?() }
            },
            Defaults.observe(keys: .lastRegionHotkeyKeyCode, .lastRegionHotkeyMods) { [weak self] in
                self?.lastRegionHotKey = self?.makeHotKey(
                    keyCode: Defaults[.lastRegionHotkeyKeyCode],
                    modifiers: Defaults[.lastRegionHotkeyMods]
                ) { [weak self] in self?.onCaptureLastRegion?() }
            },
            Defaults.observe(keys: .windowPickerHotkeyKeyCode, .windowPickerHotkeyMods) { [weak self] in
                self?.windowPickerHotKey = self?.makeHotKey(
                    keyCode: Defaults[.windowPickerHotkeyKeyCode],
                    modifiers: Defaults[.windowPickerHotkeyMods]
                ) { [weak self] in self?.onCaptureWindowPicker?() }
            },
            Defaults.observe(keys: .activeWindowHotkeyKeyCode, .activeWindowHotkeyMods) { [weak self] in
                self?.activeWindowHotKey = self?.makeHotKey(
                    keyCode: Defaults[.activeWindowHotkeyKeyCode],
                    modifiers: Defaults[.activeWindowHotkeyMods]
                ) { [weak self] in self?.onCaptureActiveWindow?() }
            },
            Defaults.observe(.clipboardHistoryEnabled) { [weak self] _ in
                self?.registerClipboardHotKey()
            },
            Defaults.observe(.workflowProfiles) { [weak self] _ in
                self?.registerWorkflowHotKeys()
            },
            Defaults.observe(.actionHotkeys) { [weak self] _ in
                self?.registerActionHotKeys()
            },
        ]
    }

    // MARK: - Factory

    private func makeHotKey(keyCode: UInt32, modifiers: UInt32, handler: @escaping () -> Void) -> HotKey? {
        guard HotkeyRules.isAssigned(keyCode: keyCode, modifiers: modifiers),
              let key = Key(carbonKeyCode: keyCode) else { return nil }
        let flags = CarbonModifiers.toNSFlags(modifiers)
        let hk = HotKey(key: key, modifiers: flags)
        hk.keyDownHandler = handler
        hk.isPaused = isSuspended
        return hk
    }
}

extension Notification.Name {
    /// Posted by the shortcut fields in Settings; `object` is whether one is recording.
    static let hotkeyRecordingChanged = Notification.Name("ReticleHotkeyRecordingChanged")
}
