import Defaults
import Foundation

/// Actions that can be given a global hotkey, besides the main captures.
public enum HotkeyAction: String, CaseIterable, Codable, Sendable {
    case captureAllScreens
    case scrollCapture
    case captureText
    case scanCode
    case colorPicker
    case recordRegion
    case recordScreen
    case editImage
    case uploadFile
    case uploadClipboard
    case captureHistory
    case autoCapture

    public var title: String {
        switch self {
        case .captureAllScreens: return "Capture All Screens"
        case .scrollCapture: return "Scroll Capture"
        case .captureText: return "Capture Text"
        case .scanCode: return "Scan QR Code"
        case .colorPicker: return "Color Picker"
        case .recordRegion: return "Record Region / Stop"
        case .recordScreen: return "Record Screen / Stop"
        case .editImage: return "Open for Editing"
        case .uploadFile: return "Upload File"
        case .uploadClipboard: return "Upload from Clipboard"
        case .captureHistory: return "Capture History"
        case .autoCapture: return "Start / Stop Auto Capture"
        }
    }
}

/// A key combination, in Carbon key codes and modifiers.
public struct StoredHotkey: Codable, Hashable, Sendable, Defaults.Serializable {
    public var keyCode: UInt32
    public var modifiers: UInt32

    public init(keyCode: UInt32 = 0, modifiers: UInt32 = 0) {
        self.keyCode = keyCode
        self.modifiers = modifiers
    }

    public var isAssigned: Bool { HotkeyRules.isAssigned(keyCode: keyCode, modifiers: modifiers) }

    /// The combinations used more than once. The system gives such a hotkey to
    /// only one of its actions, without saying so.
    public static func duplicates(in hotkeys: [StoredHotkey]) -> Set<StoredHotkey> {
        var seen: Set<StoredHotkey> = []
        return Set(hotkeys.filter { $0.isAssigned && !seen.insert($0).inserted })
    }
}

public extension Defaults.Keys {
    /// Hotkeys of ``HotkeyAction``s by raw value. None are assigned at first.
    static let actionHotkeys = Key<[String: StoredHotkey]>("actionHotkeys", default: [:])
}
