import XCTest

@testable import ReticleOverlay

/// Tool shortcuts are assigned by hand, so the one failure mode that matters is
/// two tools claiming the same key — the second one would be unreachable.
final class ToolShortcutsTests: XCTestCase {

    func testEveryShortcutKeyIsUnique() {
        let keys = AnnotationTool.allCases.compactMap(\.shortcutKey)
        XCTAssertEqual(keys.count, Set(keys).count, "two tools share a shortcut key")
    }

    func testKeysAreLowercaseLetters() {
        for key in AnnotationTool.allCases.compactMap(\.shortcutKey) {
            XCTAssertTrue(key.isLetter && key.isLowercase, "'\(key)' is not a lowercase letter")
        }
    }

    func testLookupIsCaseInsensitive() {
        XCTAssertEqual(AnnotationTool.forShortcut("r"), .rect)
        XCTAssertEqual(AnnotationTool.forShortcut("R"), .rect)
        XCTAssertEqual(AnnotationTool.forShortcut("v"), .select)
    }

    func testUnassignedKeyResolvesToNothing() {
        XCTAssertNil(AnnotationTool.forShortcut("1"))
        XCTAssertNil(AnnotationTool.forShortcut("g"))
    }

    /// The text variants deliberately have no key; they are style switches.
    func testTextVariantsHaveNoKey() {
        XCTAssertNil(AnnotationTool.textOutline.shortcutKey)
        XCTAssertNil(AnnotationTool.textBackground.shortcutKey)
    }

    func testCheatSheetCoversEveryAssignedKey() {
        let assigned = AnnotationTool.allCases.compactMap(\.shortcutKey)
        XCTAssertEqual(AnnotationTool.shortcutCheatSheet.count, assigned.count)
        XCTAssertFalse(AnnotationTool.shortcutCheatSheet.contains { $0.name.isEmpty })
    }
}
