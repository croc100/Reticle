import Foundation
import XCTest

@testable import ReticleUploaders

final class SFTPHostKeyTests: XCTestCase {
    private let batch = URL(fileURLWithPath: "/tmp/batch")

    private func options(_ config: SFTPUploader.Config, hostKeyCommand: URL? = nil) -> [String] {
        let args = SFTPUploader(config: config).arguments(batch: batch, hostKeyCommand: hostKeyCommand)
        return zip(args, args.dropFirst()).filter { $0.0 == "-o" }.map(\.1)
    }

    // MARK: Host key

    func testFingerprintIsNormalised() {
        XCTAssertEqual(SFTPUploader.Config.normalizeFingerprint(" SHA256:AbC+/12= \n"), "AbC+/12")
        XCTAssertEqual(SFTPUploader.Config.normalizeFingerprint("sha256:xyz"), "xyz")
        XCTAssertEqual(SFTPUploader.Config.normalizeFingerprint(""), "")
    }

    func testHostKeyIsAlwaysChecked() {
        let plain = options(.init(host: "h", username: "u"))
        XCTAssertTrue(plain.contains("StrictHostKeyChecking=yes"))
        XCTAssertFalse(plain.contains { $0.hasPrefix("UserKnownHostsFile") })

        let pinned = options(.init(host: "h", username: "u", hostKeySHA256: "abc"),
                             hostKeyCommand: URL(fileURLWithPath: "/tmp/hostkey"))
        XCTAssertTrue(pinned.contains("StrictHostKeyChecking=yes"))
        XCTAssertTrue(pinned.contains("UserKnownHostsFile=/dev/null"))
        XCTAssertTrue(pinned.contains("KnownHostsCommand=/tmp/hostkey %f %H %t %K"))
    }

    func testFingerprintCannotInjectShellCode() throws {
        let good = SFTPUploader(config: .init(host: "h", username: "u", hostKeySHA256: "SHA256:aB+/9="))
        XCTAssertTrue(try good.hostKeyScript().contains("'SHA256:aB+/9'"))
        let bad = SFTPUploader(config: .init(host: "h", username: "u", hostKeySHA256: "a'; id; '"))
        XCTAssertThrowsError(try bad.hostKeyScript())
    }

    func testHostKeyErrorsAreRecognised() {
        guard case .hostKeyNotTrusted = SFTPError.from(message: "Host key verification failed.", host: "h")
        else { return XCTFail("expected hostKeyNotTrusted") }
        guard case .transferFailed = SFTPError.from(message: "u@h: Permission denied (password).", host: "h")
        else { return XCTFail("expected transferFailed") }
    }

    // MARK: Authentication

    func testPasswordNeverReachesTheCommandLine() {
        let uploader = SFTPUploader(config: .init(host: "h", username: "u", password: "hunter2"))
        let args = uploader.arguments(batch: batch, hostKeyCommand: nil)
        XCTAssertFalse(args.contains { $0.contains("hunter2") })
        XCTAssertTrue(args.contains("BatchMode=no"))
    }

    func testKeyPassphraseIsNotOfferedAsPassword() {
        let opts = options(.init(host: "h", username: "u", password: "phrase", privateKeyPath: "/k"))
        XCTAssertTrue(opts.contains("PreferredAuthentications=publickey"))
    }

    // MARK: Paths

    func testHostCannotBeReadAsAnOption() {
        let args = SFTPUploader(config: .init(host: "-oProxyCommand=id", username: "u"))
            .arguments(batch: batch, hostKeyCommand: nil)
        XCTAssertEqual(args.suffix(2), ["--", "-oProxyCommand=id"])
        let ipv6 = SFTPUploader(config: .init(host: "::1", username: "u"))
        XCTAssertEqual(ipv6.arguments(batch: batch, hostKeyCommand: nil).last, "[::1]")
    }

    func testRemotePathQuoting() throws {
        XCTAssertEqual(try SFTPUploader.quote(#"/a b/"c"\d"#), #""/a b/\"c\"\\d""#)
        XCTAssertThrowsError(try SFTPUploader.quote("/a\nrm b"))
    }

    func testHomeRelativeRemotePath() {
        XCTAssertEqual(SFTPUploader(config: .init(host: "h", username: "u", remotePath: "~/shots")).remoteDirectory,
                       "./shots/")
        XCTAssertEqual(SFTPUploader(config: .init(host: "h", username: "u", remotePath: "/var/x")).remoteDirectory,
                       "/var/x/")
    }

    func testEmptyPublicURLStaysEmpty() {
        XCTAssertEqual(SFTPUploader.Config(host: "h", username: "u").publicBaseURL, "")
    }
}
