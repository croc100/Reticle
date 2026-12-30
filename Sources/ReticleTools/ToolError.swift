import Foundation

/// A tool failure, worded for the person using it.
public enum ToolError: LocalizedError, Equatable {
    case unreadableImage(String)
    case tooLarge
    case nothingToDo(String)
    case writeFailed(String)
    case video(String)

    public var errorDescription: String? {
        switch self {
        case .unreadableImage(let name): return "\(name) is not an image Reticle can read."
        case .tooLarge: return "The result would be too large to create."
        case .nothingToDo(let detail): return detail
        case .writeFailed(let name): return "Could not write \(name)."
        case .video(let detail): return detail
        }
    }
}
