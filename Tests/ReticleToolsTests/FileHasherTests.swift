@testable import ReticleTools
import XCTest

final class FileHasherTests: XCTestCase {

    private func hashes(of text: String) throws -> FileHashes {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try Data(text.utf8).write(to: url)
        defer { try? FileManager.default.removeItem(at: url) }
        return try FileHasher.hash(url)
    }

    func testKnownValues() throws {
        let result = try hashes(of: "123456789")
        XCTAssertEqual(result.crc32, "cbf43926")
        XCTAssertEqual(result.md5, "25f9e794323b453885f5181f1b624d0b")
        XCTAssertEqual(result.sha1, "f7c3bc1d808e04732adf679965ccc34ca7ae3441")
        XCTAssertEqual(result.sha256, "15e2b0d3c33891ebb0f1ef609ec419420c20e320ce94c65fbc8c3312448eb225")
        XCTAssertEqual(result.sha512.count, 128)
    }

    func testEmptyFile() throws {
        let result = try hashes(of: "")
        XCTAssertEqual(result.crc32, "00000000")
        XCTAssertEqual(result.md5, "d41d8cd98f00b204e9800998ecf8427e")
    }

    func testMatchIgnoresCaseSpacesAndLabel() throws {
        let result = try hashes(of: "123456789")
        XCTAssertEqual(result.match(" CBF43926\n"), "CRC-32")
        XCTAssertEqual(result.match("md5: 25F9E794323B453885F5181F1B624D0B"), "MD5")
        XCTAssertNil(result.match("cbf43927"))
        XCTAssertNil(result.match("  "))
    }
}
