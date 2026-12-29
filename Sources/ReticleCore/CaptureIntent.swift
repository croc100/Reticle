import Foundation

/// What the overlay's result should be used for.
///
/// The toolbar's Done button runs the configured pipeline, but ⌘C and ⌘S exist
/// to short-circuit it: "just give me the image on the clipboard" and "just put
/// the file on disk", without a trip through Settings to change the destinations.
public enum CaptureIntent: String, Sendable {
    /// Run the after-capture pipeline exactly as configured.
    case pipeline
    /// Copy to the clipboard only.
    case copyOnly
    /// Save to the screenshots folder only.
    case saveOnly

    /// Output destinations this intent forces, in the form workflow profiles use.
    /// `nil` means "leave the configured destinations alone".
    public var forcedDestinations: [String]? {
        switch self {
        case .pipeline: return nil
        case .copyOnly: return ["clipboard"]
        case .saveOnly: return ["localFile"]
        }
    }
}
