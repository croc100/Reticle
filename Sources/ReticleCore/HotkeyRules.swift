import Foundation

/// What counts as a usable global hotkey, in Carbon key codes and modifiers.
public enum HotkeyRules {

    /// Key code 0 is the A key, so "no hotkey" is zero for both values.
    public static func isAssigned(keyCode: UInt32, modifiers: UInt32) -> Bool {
        keyCode != 0 || modifiers != 0
    }

    /// What a key press means while a hotkey is being recorded.
    public enum Recording: Equatable {
        case assign
        case clear
        case cancel
        /// Not usable as a global hotkey; keep listening.
        case reject
    }

    /// A global hotkey is taken away from every other app, so a plain or
    /// Shift-only key is refused: recording "S" would stop S from typing.
    /// Function keys type nothing and are fine on their own.
    public static func interpret(keyCode: UInt32, modifiers: UInt32) -> Recording {
        if modifiers & (command | option | control) != 0 { return .assign }
        if functionKeys.contains(keyCode) { return .assign }
        if modifiers == 0 {
            switch keyCode {
            case escape:                return .cancel
            case delete, forwardDelete: return .clear
            default:                    break
            }
        }
        return .reject
    }

    // Carbon's cmdKey, optionKey and controlKey.
    private static let command: UInt32 = 256
    private static let option: UInt32 = 2048
    private static let control: UInt32 = 4096

    private static let escape: UInt32 = 53
    private static let delete: UInt32 = 51
    private static let forwardDelete: UInt32 = 117

    /// F1–F20.
    private static let functionKeys: Set<UInt32> = [
        122, 120, 99, 118, 96, 97, 98, 100, 101, 109,
        103, 111, 105, 107, 113, 106, 64, 79, 80, 90,
    ]
}
