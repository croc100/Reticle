import CryptoKit
import Foundation

/// Checksums of a file, computed together in one pass.
public struct FileHashes: Equatable, Sendable {
    public var crc32: String
    public var md5: String
    public var sha1: String
    public var sha256: String
    public var sha512: String

    public var all: [(name: String, value: String)] {
        [("CRC-32", crc32), ("MD5", md5), ("SHA-1", sha1), ("SHA-256", sha256), ("SHA-512", sha512)]
    }

    /// The checksum that `text` matches, ignoring case, spaces and a label such as `SHA256:`.
    public func match(_ text: String) -> String? {
        let wanted = (text.split(separator: ":").last.map(String.init) ?? text)
            .filter { !$0.isWhitespace }
            .lowercased()
        guard !wanted.isEmpty else { return nil }
        return all.first { $0.value == wanted }?.name
    }
}

public enum FileHasher {

    private static let chunkSize = 1 << 20

    /// Reads the file in pieces, so its size does not matter.
    public static func hash(_ url: URL, progress: (@Sendable (Double) -> Void)? = nil) throws -> FileHashes {
        let handle = try FileHandle(forReadingFrom: url)
        defer { try? handle.close() }
        let total = try handle.seekToEnd()
        try handle.seek(toOffset: 0)

        var crc = CRC32()
        var md5 = Insecure.MD5()
        var sha1 = Insecure.SHA1()
        var sha256 = SHA256()
        var sha512 = SHA512()
        var done: UInt64 = 0

        while true {
            try Task.checkCancellation()
            let count: Int = try autoreleasepool {
                guard let chunk = try handle.read(upToCount: chunkSize), !chunk.isEmpty else { return 0 }
                crc.update(chunk)
                md5.update(data: chunk)
                sha1.update(data: chunk)
                sha256.update(data: chunk)
                sha512.update(data: chunk)
                return chunk.count
            }
            if count == 0 { break }
            done += UInt64(count)
            if total > 0 { progress?(min(1, Double(done) / Double(total))) }
        }

        return FileHashes(
            crc32: String(format: "%08x", crc.value),
            md5: hex(md5.finalize()),
            sha1: hex(sha1.finalize()),
            sha256: hex(sha256.finalize()),
            sha512: hex(sha512.finalize()))
    }

    private static func hex<Digest: Sequence>(_ digest: Digest) -> String where Digest.Element == UInt8 {
        digest.map { String(format: "%02x", $0) }.joined()
    }
}

/// The CRC used by zip and png.
struct CRC32 {

    private static let table: [UInt32] = (0..<256).map { index in
        (0..<8).reduce(UInt32(index)) { value, _ in
            value & 1 == 1 ? 0xEDB8_8320 ^ (value >> 1) : value >> 1
        }
    }

    private var state: UInt32 = 0xFFFF_FFFF

    var value: UInt32 { state ^ 0xFFFF_FFFF }

    mutating func update(_ data: Data) {
        let table = Self.table
        var current = state
        data.withUnsafeBytes { (bytes: UnsafeRawBufferPointer) in
            for byte in bytes {
                current = table[Int((current ^ UInt32(byte)) & 0xFF)] ^ (current >> 8)
            }
        }
        state = current
    }
}
