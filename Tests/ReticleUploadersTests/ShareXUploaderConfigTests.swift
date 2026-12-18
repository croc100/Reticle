import Foundation
import XCTest

@testable import ReticleUploaders

/// `.sxcu` files are written by hand, by ShareX itself, and by hosting
/// providers who stopped updating years ago — the parser has to take all three.
final class ShareXUploaderConfigTests: XCTestCase {

    func testModernMultipartConfig() throws {
        let json = """
        {
          "Version": "15.0.0",
          "Name": "My Host",
          "DestinationType": "ImageUploader, FileUploader",
          "RequestMethod": "POST",
          "RequestURL": "https://up.example/api/upload",
          "Parameters": { "token": "abc" },
          "Headers": { "Authorization": "Bearer xyz" },
          "Body": "MultipartFormData",
          "Arguments": { "album": "screenshots" },
          "FileFormName": "image",
          "URL": "{json:data.url}",
          "ThumbnailURL": "{json:data.thumb}",
          "DeletionURL": "{json:data.delete}",
          "ErrorMessage": "{json:error}"
        }
        """
        let config = try ShareXUploaderConfig.parse(json: json)

        XCTAssertEqual(config.name, "My Host")
        XCTAssertEqual(config.method, "POST")
        XCTAssertEqual(config.url, "https://up.example/api/upload")
        XCTAssertEqual(config.parameters, ["token": "abc"])
        XCTAssertEqual(config.headers, ["Authorization": "Bearer xyz"])
        XCTAssertEqual(config.body, .multipartFormData)
        XCTAssertEqual(config.arguments, ["album": "screenshots"])
        XCTAssertEqual(config.fileFormField, "image")
        XCTAssertEqual(config.urlTemplate, "{json:data.url}")
        XCTAssertEqual(config.thumbnailURLTemplate, "{json:data.thumb}")
        XCTAssertEqual(config.deletionURLTemplate, "{json:data.delete}")
        XCTAssertEqual(config.errorMessageTemplate, "{json:error}")
    }

    /// Pre-13.x files used RequestType and had no Body field at all.
    func testLegacyConfigInfersMultipartFromFileFormName() throws {
        let json = """
        {
          "Name": "Old Host",
          "RequestType": "post",
          "RequestURL": "https://old.example/up.php",
          "FileFormName": "file",
          "URL": "$json:url$"
        }
        """
        let config = try ShareXUploaderConfig.parse(json: json)
        XCTAssertEqual(config.method, "POST")
        XCTAssertEqual(config.body, .multipartFormData)
        XCTAssertEqual(config.urlTemplate, "$json:url$")
    }

    /// No file field means the body is the raw file — ShareX's binary mode.
    func testMissingFileFormNameMeansBinaryBody() throws {
        let config = try ShareXUploaderConfig.parse(
            json: #"{"Name":"Raw","RequestURL":"https://raw.example/put","RequestMethod":"PUT"}"#)
        XCTAssertEqual(config.body, .binary)
        XCTAssertEqual(config.method, "PUT")
    }

    func testRedirectionResponseTypeReadsLocationHeader() throws {
        let json = """
        {"Name":"Redirect","RequestURL":"https://r.example/u","FileFormName":"f","ResponseType":"RedirectionURL"}
        """
        let config = try ShareXUploaderConfig.parse(json: json)
        XCTAssertEqual(config.urlTemplate, "{header:Location}")
    }

    func testKeysAreMatchedCaseInsensitively() throws {
        let config = try ShareXUploaderConfig.parse(
            json: #"{"name":"lower","requesturl":"https://l.example/u","fileformname":"file"}"#)
        XCTAssertEqual(config.name, "lower")
        XCTAssertEqual(config.url, "https://l.example/u")
        XCTAssertEqual(config.fileFormField, "file")
    }

    func testNameFallsBackToHost() throws {
        let config = try ShareXUploaderConfig.parse(json: #"{"RequestURL":"https://fallback.example/u"}"#)
        XCTAssertEqual(config.name, "fallback.example")
    }

    // MARK: - Rejections

    func testMissingRequestURLIsRejected() {
        XCTAssertThrowsError(try ShareXUploaderConfig.parse(json: #"{"Name":"No URL"}"#))
    }

    func testJSONBodyIsRejectedWithAnExplanation() {
        XCTAssertThrowsError(
            try ShareXUploaderConfig.parse(
                json: #"{"RequestURL":"https://j.example/u","Body":"JSON"}"#)
        ) { error in
            XCTAssertTrue("\(error)".contains("JSON"), "the message should name the unsupported body")
        }
    }

    func testGarbageIsRejected() {
        XCTAssertThrowsError(try ShareXUploaderConfig.parse(json: "not json at all"))
    }
}
