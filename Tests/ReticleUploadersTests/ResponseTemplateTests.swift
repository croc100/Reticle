import Foundation
import XCTest

@testable import ReticleUploaders

/// The response templates decide which URL ends up on the clipboard, so every
/// syntax a `.sxcu` in the wild can use has to resolve the same way ShareX
/// resolves it.
final class ResponseTemplateTests: XCTestCase {

    private func context(_ body: String, headers: [String: String] = [:], filename: String = "shot.png")
        -> ResponseTemplate.Context {
        ResponseTemplate.Context(body: Data(body.utf8), headers: headers, filename: filename)
    }

    // MARK: - Placeholders

    func testJSONPlaceholder() throws {
        let resolved = try ResponseTemplate.resolve(
            "{json:data.url}", context: context(#"{"data":{"url":"https://img.example/a.png"}}"#))
        XCTAssertEqual(resolved, "https://img.example/a.png")
    }

    func testJSONPlaceholderWithBracketIndex() throws {
        let resolved = try ResponseTemplate.resolve(
            "{json:files[1].url}",
            context: context(#"{"files":[{"url":"https://a.example/0"},{"url":"https://a.example/1"}]}"#))
        XCTAssertEqual(resolved, "https://a.example/1")
    }

    func testDollarPrefixedJSONPathIsAccepted() throws {
        let resolved = try ResponseTemplate.resolve(
            "{json:$.data.link}", context: context(#"{"data":{"link":"https://x.example/y"}}"#))
        XCTAssertEqual(resolved, "https://x.example/y")
    }

    func testLegacyDollarSyntax() throws {
        let resolved = try ResponseTemplate.resolve(
            "$json:url$", context: context(#"{"url":"https://legacy.example/z.png"}"#))
        XCTAssertEqual(resolved, "https://legacy.example/z.png")
    }

    func testLiteralTextAroundPlaceholder() throws {
        let resolved = try ResponseTemplate.resolve(
            "https://cdn.example/{json:key}", context: context(#"{"key":"abc123.png"}"#))
        XCTAssertEqual(resolved, "https://cdn.example/abc123.png")
    }

    func testResponsePlaceholderReturnsWholeBody() throws {
        let resolved = try ResponseTemplate.resolve("{response}", context: context("https://plain.example/a "))
        XCTAssertEqual(resolved, "https://plain.example/a")
    }

    func testHeaderPlaceholderIsCaseInsensitive() throws {
        let resolved = try ResponseTemplate.resolve(
            "{header:location}", context: context("", headers: ["Location": "https://redirect.example/f"]))
        XCTAssertEqual(resolved, "https://redirect.example/f")
    }

    func testFilenamePlaceholder() throws {
        let resolved = try ResponseTemplate.resolve(
            "https://files.example/{filename}", context: context("", filename: "capture.png"))
        XCTAssertEqual(resolved, "https://files.example/capture.png")
    }

    /// Reticle's own settings field has always been a bare dot path; imports
    /// must not break configurations that already work.
    func testBarePathStillResolvesAsJSONPath() throws {
        let resolved = try ResponseTemplate.resolve(
            "data.url", context: context(#"{"data":{"url":"https://img.example/a.png"}}"#))
        XCTAssertEqual(resolved, "https://img.example/a.png")
    }

    func testEmptyTemplateIsTheWholeBody() throws {
        let resolved = try ResponseTemplate.resolve("", context: context(" https://body.example/a\n"))
        XCTAssertEqual(resolved, "https://body.example/a")
    }

    func testNumericJSONValueIsStringified() throws {
        let resolved = try ResponseTemplate.resolve("{json:id}", context: context(#"{"id":4821}"#))
        XCTAssertEqual(resolved, "4821")
    }

    // MARK: - Failures

    func testUnknownPlaceholderIsRejected() {
        XCTAssertThrowsError(try ResponseTemplate.resolve("{nope:x}", context: context("{}")))
    }

    func testMissingHeaderIsRejected() {
        XCTAssertThrowsError(try ResponseTemplate.resolve("{header:Location}", context: context("")))
    }

    func testNonURLResultIsRejectedByResolveURL() {
        XCTAssertThrowsError(
            try ResponseTemplate.resolveURL("{json:msg}", context: context(#"{"msg":"not a url"}"#)))
    }

    func testOptionalURLReturnsNilForEmptyTemplate() {
        XCTAssertNil(ResponseTemplate.resolveOptionalURL("", context: context("{}")))
    }

    func testOptionalURLReturnsNilWhenPathIsAbsent() {
        XCTAssertNil(ResponseTemplate.resolveOptionalURL("{json:deletion}", context: context(#"{"url":"x"}"#)))
    }

    // MARK: - Path splitting

    func testComponentsNormalisesBracketsAndPrefix() {
        XCTAssertEqual(ResponseTemplate.components(of: "$.files[0].url"), ["files", "0", "url"])
        XCTAssertEqual(ResponseTemplate.components(of: "a.b.2"), ["a", "b", "2"])
    }
}
