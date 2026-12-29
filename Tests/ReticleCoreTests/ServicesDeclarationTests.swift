import Foundation
import XCTest

/// The Services menu is wired by name: `NSServices[].NSMessage` in Info.plist has
/// to match an `@objc` method on the provider. A mismatch fails silently — the
/// menu item appears and does nothing — so it is checked here instead.
final class ServicesDeclarationTests: XCTestCase {

    private var repositoryRoot: URL {
        URL(fileURLWithPath: #filePath)          // …/Tests/ReticleCoreTests/ServicesDeclarationTests.swift
            .deletingLastPathComponent()         // …/Tests/ReticleCoreTests
            .deletingLastPathComponent()         // …/Tests
            .deletingLastPathComponent()         // repository root
    }

    private func services() throws -> [[String: Any]] {
        let data = try Data(contentsOf: repositoryRoot.appendingPathComponent("App/Info.plist"))
        let plist = try PropertyListSerialization.propertyList(from: data, format: nil)
        let root = try XCTUnwrap(plist as? [String: Any])
        return try XCTUnwrap(root["NSServices"] as? [[String: Any]], "Info.plist declares no services")
    }

    private func providerSource() throws -> String {
        try String(contentsOf: repositoryRoot.appendingPathComponent("App/ServicesProvider.swift"),
                   encoding: .utf8)
    }

    func testEveryServiceIsFullyDeclared() throws {
        let entries = try services()
        XCTAssertFalse(entries.isEmpty)

        for entry in entries {
            let message = try XCTUnwrap(entry["NSMessage"] as? String, "a service has no NSMessage")
            XCTAssertFalse(message.isEmpty)

            let menu = try XCTUnwrap(entry["NSMenuItem"] as? [String: Any], "\(message) has no menu item")
            let title = try XCTUnwrap(menu["default"] as? String, "\(message) has no menu title")
            XCTAssertTrue(title.contains("Reticle"), "'\(title)' should name the app")

            let sendTypes = try XCTUnwrap(entry["NSSendTypes"] as? [String], "\(message) declares no send types")
            XCTAssertFalse(sendTypes.isEmpty)
        }
    }

    func testEveryDeclaredMessageHasAMethod() throws {
        let source = try providerSource()
        for entry in try services() {
            let message = try XCTUnwrap(entry["NSMessage"] as? String)
            XCTAssertTrue(
                source.contains("func \(message)("),
                "Info.plist declares '\(message)' but ServicesProvider has no such method")
        }
    }

    /// Services are invoked by the system, so the methods must stay exposed to
    /// the Objective-C runtime.
    func testProviderMethodsAreObjCExposed() throws {
        let source = try providerSource()
        for entry in try services() {
            let message = try XCTUnwrap(entry["NSMessage"] as? String)
            guard let range = source.range(of: "func \(message)(") else { continue }
            let preceding = source[source.startIndex..<range.lowerBound].suffix(80)
            XCTAssertTrue(preceding.contains("@objc"), "\(message) is not marked @objc")
        }
    }
}
