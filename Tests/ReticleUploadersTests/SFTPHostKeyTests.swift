import Foundation
import XCTest

@testable import ReticleUploaders

final class SFTPHostKeyTests: XCTestCase {
    func testFingerprintIsNormalised() {
        XCTAssertEqual(SFTPUploader.Config.normalizeFingerprint(" SHA256:AbC+/12= \n"), "AbC+/12")
        XCTAssertEqual(SFTPUploader.Config.normalizeFingerprint("sha256:xyz"), "xyz")
        XCTAssertEqual(SFTPUploader.Config.normalizeFingerprint(""), "")
    }

    func testPinnedFingerprintIsPassedToCurl() {
        let uploader = SFTPUploader(config: .init(host: "h", username: "u", hostKeySHA256: "SHA256:abc"))
        var args: [String] = []
        uploader.appendHostKeyArgs(to: &args)
        XCTAssertEqual(args, ["--hostpubsha256", "abc"])
    }

    func testNoFingerprintFallsBackToKnownHosts() {
        let uploader = SFTPUploader(config: .init(host: "h", username: "u"))
        var args: [String] = []
        uploader.appendHostKeyArgs(to: &args)
        XCTAssertTrue(args.isEmpty)
    }

    func testCurlNeverRunsWithInsecure() throws {
        let source = try String(contentsOf: URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("Sources/ReticleUploaders/SFTPUploader.swift"), encoding: .utf8)
        XCTAssertFalse(source.contains("\"--insecure\""))
        XCTAssertFalse(source.contains("\"-k\""))
    }

    func testHostKeyErrorsAreRecognised() {
        let rejected = SFTPError.from(
            curlError: "curl: (60) SSL peer certificate or SSH remote key was not OK", host: "h")
        guard case .hostKeyNotTrusted = rejected else { return XCTFail("expected hostKeyNotTrusted") }

        let mismatch = SFTPError.from(
            curlError: "Denied establishing ssh session: mismatch sha256 fingerprint", host: "h")
        guard case .hostKeyNotTrusted = mismatch else { return XCTFail("expected hostKeyNotTrusted") }

        let other = SFTPError.from(curlError: "curl: (67) Login denied", host: "h")
        guard case .transferFailed = other else { return XCTFail("expected transferFailed") }
    }
}
