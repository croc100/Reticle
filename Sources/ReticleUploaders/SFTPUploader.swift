import CoreGraphics
import Foundation
import ImageIO
import UniformTypeIdentifiers

/// Uploads a screenshot to a remote server via SFTP using the system curl binary.
///
/// Credentials are passed through a temporary `.netrc` file (never on the command line)
/// so they cannot be captured by other processes via `ps`. The temp file is always
/// deleted — even if the transfer fails.
///
/// Authentication precedence:
/// 1. Private key file (if `config.privateKeyPath` is non-empty)
/// 2. Password via `.netrc` (if `config.password` is non-empty)
///
/// The server's host key is always verified: against `config.hostKeySHA256` when
/// set, otherwise against `~/.ssh/known_hosts` (curl's default without `--insecure`).
/// Skipping the check would let anyone on the network path pose as the server and
/// collect the password.
public struct SFTPUploader: Uploader, Sendable {

    public struct Config: Sendable {
        /// Hostname or IP of the SFTP server.
        public var host: String
        /// SSH port. Default: 22.
        public var port: Int
        /// SSH username.
        public var username: String
        /// SSH password. Leave empty when using key authentication.
        public var password: String
        /// Absolute path to the PEM-encoded private key on the local machine.
        /// Leave empty to use password authentication.
        public var privateKeyPath: String
        /// Remote directory path, e.g. "/var/www/screenshots/". Must end with "/".
        public var remotePath: String
        /// Base URL prepended to the filename to form the public link,
        /// e.g. "https://cdn.example.com/screenshots/".
        public var publicBaseURL: String
        /// Base64 SHA256 fingerprint of the server's host key, without the
        /// "SHA256:" prefix. Empty = verify against ~/.ssh/known_hosts.
        public var hostKeySHA256: String

        public init(host: String, port: Int = 22, username: String, password: String = "",
                    privateKeyPath: String = "", remotePath: String = "/",
                    publicBaseURL: String = "", hostKeySHA256: String = "") {
            self.host = host; self.port = port; self.username = username
            self.password = password; self.privateKeyPath = privateKeyPath
            self.remotePath = remotePath.hasSuffix("/") ? remotePath : remotePath + "/"
            self.publicBaseURL = publicBaseURL.hasSuffix("/") ? publicBaseURL : publicBaseURL + "/"
            self.hostKeySHA256 = Self.normalizeFingerprint(hostKeySHA256)
        }

        /// Accepts "SHA256:abc…", "abc…" or "abc…=" and returns the bare base64.
        public static func normalizeFingerprint(_ raw: String) -> String {
            var value = raw.trimmingCharacters(in: .whitespacesAndNewlines)
            if value.uppercased().hasPrefix("SHA256:") { value = String(value.dropFirst(7)) }
            while value.hasSuffix("=") { value.removeLast() }
            return value
        }
    }

    public let config: Config

    public init(config: Config) { self.config = config }

    public var displayName: String { "SFTP" }

    // MARK: - Upload

    /// curl streams the file itself, so there is no byte-level progress to
    /// report here; the UI shows an indeterminate state for SFTP.
    public func upload(
        _ payload: UploadPayload,
        progress: UploadProgressHandler? = nil
    ) async throws -> UploadResult {
        let ext = (payload.filename as NSString).pathExtension
        let filename = "reticle_\(Int(Date().timeIntervalSince1970)).\(ext.isEmpty ? "png" : ext.lowercased())"

        // 1. Write the payload to a temp file for curl to stream.
        let tmpImage = FileManager.default.temporaryDirectory
            .appendingPathComponent(filename)
        try payload.data.write(to: tmpImage, options: .atomic)
        defer { try? FileManager.default.removeItem(at: tmpImage) }

        // 2. Write a temp .netrc for password auth.
        let netrcURL = try config.password.isEmpty || !config.privateKeyPath.isEmpty
            ? nil : makeNetrcFile()
        defer { if let u = netrcURL { try? FileManager.default.removeItem(at: u) } }

        // 3. Build curl arguments.
        let remoteURL = "sftp://\(config.username)@\(config.host):\(config.port)\(config.remotePath)\(filename)"
        var args = ["--upload-file", tmpImage.path, "--silent", "--show-error", remoteURL]
        appendHostKeyArgs(to: &args)
        appendAuthArgs(to: &args, netrcURL: netrcURL)

        // 4. Run curl.
        let output = try await runProcess("/usr/bin/curl", arguments: args)
        if !output.errorOutput.isEmpty {
            throw SFTPError.from(curlError: output.errorOutput, host: config.host)
        }

        // 5. Return the public URL.
        let base = config.publicBaseURL.isEmpty
            ? "sftp://\(config.host)\(config.remotePath)"
            : config.publicBaseURL
        guard let url = URL(string: base + filename) else {
            throw SFTPError.invalidPublicURL(base + filename)
        }
        return UploadResult(url: url, destination: displayName)
    }

    /// Verifies that a directory listing of `remotePath` succeeds.
    public func testConnection() async throws {
        let netrcURL = try config.password.isEmpty || !config.privateKeyPath.isEmpty
            ? nil : makeNetrcFile()
        defer { if let u = netrcURL { try? FileManager.default.removeItem(at: u) } }

        let remote = "sftp://\(config.username)@\(config.host):\(config.port)\(config.remotePath)"
        var args = ["--list-only", "--silent", "--show-error", remote]
        appendHostKeyArgs(to: &args)
        appendAuthArgs(to: &args, netrcURL: netrcURL)

        let output = try await runProcess("/usr/bin/curl", arguments: args)
        if !output.errorOutput.isEmpty {
            throw SFTPError.from(curlError: output.errorOutput, host: config.host)
        }
    }

    // MARK: - Helpers

    /// Creates a temp .netrc with 0o600 permissions atomically (file appears with correct permissions from the start).
    private func makeNetrcFile() throws -> URL {
        let content = "machine \(config.host)\nlogin \(config.username)\npassword \(config.password)\n"
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("reticle_netrc_\(UUID().uuidString)")
        guard let data = content.data(using: .utf8),
              FileManager.default.createFile(
                atPath: url.path, contents: data,
                attributes: [.posixPermissions: NSNumber(value: Int16(0o600))])
        else { throw SFTPError.transferFailed("Failed to write credentials file") }
        return url
    }

    /// Pins the host key when a fingerprint is configured. Without one curl checks
    /// ~/.ssh/known_hosts and refuses unknown or changed keys.
    func appendHostKeyArgs(to args: inout [String]) {
        if !config.hostKeySHA256.isEmpty {
            args += ["--hostpubsha256", config.hostKeySHA256]
        }
    }

    private func appendAuthArgs(to args: inout [String], netrcURL: URL?) {
        if let nc = netrcURL {
            args += ["--netrc-file", nc.path]
        } else if !config.privateKeyPath.isEmpty {
            args += ["--key", config.privateKeyPath]
        }
    }


    private func runProcess(_ executable: String,
                            arguments: [String]) async throws -> (output: String, errorOutput: String) {
        return try await withCheckedThrowingContinuation { continuation in
            let proc = Process()
            proc.executableURL = URL(fileURLWithPath: executable)
            proc.arguments = arguments

            let stdoutPipe = Pipe()
            let stderrPipe = Pipe()
            proc.standardOutput = stdoutPipe
            proc.standardError  = stderrPipe

            proc.terminationHandler = { _ in
                let out = String(data: stdoutPipe.fileHandleForReading.readDataToEndOfFile(),
                                 encoding: .utf8) ?? ""
                let err = String(data: stderrPipe.fileHandleForReading.readDataToEndOfFile(),
                                 encoding: .utf8) ?? ""
                continuation.resume(returning: (out, err))
            }
            do {
                try proc.run()
            } catch {
                continuation.resume(throwing: error)
            }
        }
    }
}

// MARK: - Errors

public enum SFTPError: Error, LocalizedError {
    case imageEncodingFailed
    case transferFailed(String)
    case invalidPublicURL(String)
    case hostKeyNotTrusted(host: String, detail: String)

    /// curl reports a rejected host key as error 60 ("SSL peer certificate or
    /// SSH remote key was not OK") or with a known_hosts / fingerprint message.
    static func from(curlError: String, host: String) -> SFTPError {
        let lower = curlError.lowercased()
        let hostKeyMarkers = ["(60)", "remote key", "host key", "known_hosts", "known hosts", "fingerprint"]
        if hostKeyMarkers.contains { lower.contains($0) } {
            return .hostKeyNotTrusted(host: host, detail: curlError)
        }
        return .transferFailed(curlError)
    }

    public var errorDescription: String? {
        switch self {
        case .imageEncodingFailed:      return "Failed to encode image as PNG for SFTP upload."
        case .transferFailed(let msg):  return "SFTP transfer failed: \(msg)"
        case .invalidPublicURL(let u):  return "Could not form a valid URL from: \(u)"
        case .hostKeyNotTrusted(let host, _):
            return "Reticle could not verify the SFTP server \(host): its host key is not in "
                + "~/.ssh/known_hosts or does not match the fingerprint in Settings. For a new server, "
                + "connect once with `ssh` in Terminal or paste its SHA256 fingerprint in Settings → Pipeline. "
                + "If the key changed unexpectedly, someone may be impersonating the server."
        }
    }
}
