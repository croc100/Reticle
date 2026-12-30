@testable import ReticleCore
import XCTest

final class HotkeyActionTests: XCTestCase {

    func testDuplicatesIgnoreUnassignedHotkeys() {
        let first = StoredHotkey(keyCode: 19, modifiers: 768)
        let second = StoredHotkey(keyCode: 20, modifiers: 768)
        XCTAssertEqual(StoredHotkey.duplicates(in: [first, second, first, .init(), .init()]), [first])
        XCTAssertEqual(StoredHotkey.duplicates(in: [first, second]), [])
    }

    func testTitlesAreDistinct() {
        XCTAssertEqual(Set(HotkeyAction.allCases.map(\.title)).count, HotkeyAction.allCases.count)
    }
}
