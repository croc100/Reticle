import XCTest
@testable import ReticleCore

final class HotkeyRulesTests: XCTestCase {

    private let command: UInt32 = 256
    private let shift: UInt32 = 512

    func testTheAKeyCanBeAssigned() {
        XCTAssertTrue(HotkeyRules.isAssigned(keyCode: 0, modifiers: command))
        XCTAssertFalse(HotkeyRules.isAssigned(keyCode: 0, modifiers: 0))
    }

    func testKeysThatWouldStopTypingAreRefused() {
        XCTAssertEqual(HotkeyRules.interpret(keyCode: 1, modifiers: 0), .reject)
        XCTAssertEqual(HotkeyRules.interpret(keyCode: 1, modifiers: shift), .reject)
        XCTAssertEqual(HotkeyRules.interpret(keyCode: 1, modifiers: command), .assign)
        XCTAssertEqual(HotkeyRules.interpret(keyCode: 19, modifiers: command | shift), .assign)
    }

    func testFunctionKeysWorkAlone() {
        XCTAssertEqual(HotkeyRules.interpret(keyCode: 96, modifiers: 0), .assign)
        XCTAssertEqual(HotkeyRules.interpret(keyCode: 96, modifiers: shift), .assign)
    }

    func testEscapeCancelsAndDeleteClears() {
        XCTAssertEqual(HotkeyRules.interpret(keyCode: 53, modifiers: 0), .cancel)
        XCTAssertEqual(HotkeyRules.interpret(keyCode: 51, modifiers: 0), .clear)
        XCTAssertEqual(HotkeyRules.interpret(keyCode: 117, modifiers: 0), .clear)
    }
}
