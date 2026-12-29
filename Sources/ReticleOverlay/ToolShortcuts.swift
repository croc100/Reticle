import Foundation

/// Single-key shortcuts for the annotation toolbar.
///
/// ShareX's editor is driven from the keyboard — you switch tools without ever
/// leaving the drag — and that is most of what makes it feel fast.  Keys follow
/// the conventions of drawing apps where they exist (V select, R rectangle,
/// E ellipse, T text, P pen) so muscle memory carries over.
public extension AnnotationTool {

    /// The letter that activates this tool, pressed on its own.
    var shortcutKey: Character? {
        switch self {
        case .region:         return "q"
        case .freehand:       return "w"
        case .select:         return "v"
        case .rect:           return "r"
        case .ellipse:        return "e"
        case .line:           return "l"
        case .arrow:          return "a"
        case .freehandArrow:  return "f"
        case .text:           return "t"
        case .step:           return "n"
        case .highlight:      return "h"
        case .pen:            return "p"
        case .blur:           return "b"
        case .pixelate:       return "x"
        case .blackout:       return "k"
        case .speechBalloon:  return "s"
        case .spotlight:      return "o"
        case .magnify:        return "m"
        case .emoji:          return "j"
        case .cursor:         return "u"
        case .image:          return "i"
        case .crop:           return "c"
        case .eraser:         return "z"
        case .ruler:          return "y"
        case .textOutline, .textBackground:
            // Variants of the text tool; switched from the toolbar's style picker.
            return nil
        }
    }

    /// Human-readable tool name, for the shortcut cheat sheet.
    var displayName: String {
        switch self {
        case .region:         return "Region select"
        case .freehand:       return "Freehand region"
        case .select:         return "Select / Move"
        case .rect:           return "Rectangle"
        case .ellipse:        return "Ellipse"
        case .line:           return "Line"
        case .arrow:          return "Arrow"
        case .freehandArrow:  return "Freehand arrow"
        case .text:           return "Text"
        case .textOutline:    return "Text (outline)"
        case .textBackground: return "Text (background)"
        case .highlight:      return "Highlight"
        case .pen:            return "Pen"
        case .step:           return "Step number"
        case .blur:           return "Blur"
        case .pixelate:       return "Pixelate"
        case .blackout:       return "Blackout"
        case .speechBalloon:  return "Speech balloon"
        case .spotlight:      return "Spotlight"
        case .magnify:        return "Magnify"
        case .emoji:          return "Emoji"
        case .cursor:         return "Cursor stamp"
        case .image:          return "Insert image"
        case .crop:           return "Crop"
        case .eraser:         return "Eraser"
        case .ruler:          return "Ruler"
        }
    }

    /// The tool a pressed key selects, if any.
    static func forShortcut(_ key: Character) -> AnnotationTool? {
        let lowered = Character(key.lowercased())
        return allCases.first { $0.shortcutKey == lowered }
    }

    /// Tools that have a key, in toolbar order — the cheat sheet's contents.
    static var shortcutCheatSheet: [(key: Character, name: String)] {
        allCases.compactMap { tool in
            guard let key = tool.shortcutKey else { return nil }
            return (key, tool.displayName)
        }
    }
}
