import Foundation
import XCTest

@testable import ReticleUploaders

/// What actually goes on the wire for each ShareX body type.
final class CustomHTTPRequestTests: XCTestCase {

    private let payload = UploadPayload(
        data: Data("PNGBYTES".utf8), filename: "shot.png", contentType: "image/png")

    private func request(_ config: CustomHTTPUploader.Config) throws -> URLRequest {
        try CustomHTTPUploader(config: config).buildRequest(payload: payload, filename: payload.filename)
    }

    func testMultipartCarriesArgumentsAndFile() throws {
        let built = try request(CustomHTTPUploader.Config(
            url: "https://up.example/api",
            body: .multipartFormData,
            arguments: ["album": "shots"],
            fileFormField: "image"))

        let contentType = built.value(forHTTPHeaderField: "Content-Type") ?? ""
        XCTAssertTrue(contentType.hasPrefix("multipart/form-data; boundary="))

        let body = String(decoding: built.httpBody ?? Data(), as: UTF8.self)
        XCTAssertTrue(body.contains("name=\"album\""))
        XCTAssertTrue(body.contains("shots"))
        XCTAssertTrue(body.contains("name=\"image\"; filename=\"shot.png\""))
        XCTAssertTrue(body.contains("Content-Type: image/png"))
        XCTAssertTrue(body.contains("PNGBYTES"))
    }

    func testBinaryBodyIsTheFileItself() throws {
        let built = try request(CustomHTTPUploader.Config(
            method: "PUT", url: "https://up.example/raw", body: .binary, fileFormField: ""))
        XCTAssertEqual(built.httpMethod, "PUT")
        XCTAssertEqual(built.value(forHTTPHeaderField: "Content-Type"), "image/png")
        XCTAssertEqual(built.httpBody, payload.data)
    }

    func testParametersBecomeQueryItems() throws {
        let built = try request(CustomHTTPUploader.Config(
            url: "https://up.example/api?existing=1",
            parameters: ["token": "abc", "name": "{filename}"],
            fileFormField: "file"))
        let query = built.url?.query ?? ""
        XCTAssertTrue(query.contains("existing=1"))
        XCTAssertTrue(query.contains("token=abc"))
        XCTAssertTrue(query.contains("name=shot.png"), "the {filename} placeholder should be substituted")
    }

    /// A bodyless destination has nowhere else to put its arguments.
    func testNoneBodySendsArgumentsAsQuery() throws {
        let built = try request(CustomHTTPUploader.Config(
            url: "https://up.example/api", body: .none, arguments: ["key": "v"], fileFormField: ""))
        XCTAssertNil(built.httpBody)
        XCTAssertTrue((built.url?.query ?? "").contains("key=v"))
    }

    func testFormURLEncodedBodyIsSortedAndEscaped() {
        let body = CustomHTTPUploader.formURLEncodedBody(["b": "x y", "a": "1"])
        XCTAssertEqual(body, "a=1&b=x%20y")
    }

    func testHeadersAreSubstituted() throws {
        let built = try request(CustomHTTPUploader.Config(
            url: "https://up.example/api",
            headers: ["X-Name": "{filename}"],
            fileFormField: "file"))
        XCTAssertEqual(built.value(forHTTPHeaderField: "X-Name"), "shot.png")
    }

    func testInvalidURLIsRejectedBeforeSending() {
        XCTAssertThrowsError(try request(CustomHTTPUploader.Config(url: "not a url")))
    }
}
