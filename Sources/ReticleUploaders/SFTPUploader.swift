import CoreGraphics
import Foundation
import ImageIO
import UniformTypeIdentifiers

/// Uploads a file to a remote server with the system `sftp` (OpenSSH).
///
/// The curl that ships with macOS is built without SFTP support, so it cannot be
/// used here. OpenSSH is part of every macOS install and also honours the user's
/// `~/.ssh/config` and ssh-agent.
///
/// Secrets never appear on a command line, where other processes could read them
/// with `ps`: the password is handed to ssh by an askpass helper that reads it from
/// a file in a private temporary directory, which is deleted when the transfer ends.
///
/// Authentication:
/// 1. `config.privateKeyPath`, if set; `config.password` is then the key's passphrase.
/// 2. Otherwise `config.password`, if set.
/// 3. Otherwise ssh-agent and the default keys in `~/.ssh`.
///
/// The server's host key is always verified: against `config.hostKeySHA256` when
/// set, otherwise against `~/.ssh/known_hosts`. Skipping the check would let anyone
/// on the network path pose as the server and collect the password.
public struct SFTPUploader: Uploader, Sendable {

    public struct Config: Sendable {
        /// Hostname or IP of the SFTP server.
        public var host: String
        /// SSH port. Default: 22.
        public var port: Int
        /// SSH username.
        public var username: String
        /// SSH password, or the passphrase of `privateKeyPath` when that is set.
        public var password: String
        /// Path to the private key on the local machine.
        /// Leave empty to use password authentication.
        public var privateKeyPath: String
        /// Remote directory path, e.g. "/var/www/screenshots/". Relative paths and
        /// paths starting with "~/" are resolved from the login directory.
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
            self.publicBaseURL = publicBaseURL.isEmpty || publicBaseURL.hasSuffix("/")
                ? publicBaseURL : publicBaseURL + "/"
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

    /// sftp only reports progress to a terminal, so there is no byte-level progress
    /// to pass on; the UI shows an indeterminate state for SFTP.
    public func upload(
        _ payload: UploadPayload,
        progress: UploadProgressHandler? = nil
    ) async throws -> UploadResult {
        let ext = (payload.filename as NSString).pathExtension
        // The random part keeps two uploads in one second apart, and links unguessable.
        let stem = "reticle_\(Int(Date().timeIntervalSince1970))_\(UUID().uuidString.prefix(8).lowercased())"
        let filename = "\(stem).\(ext.isEmpty ? "png" : ext.lowercased())"

        // Form the link first, so a bad public URL fails before anything is uploaded.
        let base = config.publicBaseURL.isEmpty
            ? "sftp://\(config.host)\(config.remotePath)"
            : config.publicBaseURL
        guard let url = URL(string: base + filename) else {
            throw SFTPError.invalidPublicURL(base + filename)
        }

        try await withSession { session in
            let local = session.appendingPathComponent("payload")
            try Self.writePrivate(payload.data, to: local)
            return "put \(try Self.quote(local.path)) \(try Self.quote(remoteDirectory + filename))"
        }
        return UploadResult(url: url, destination: displayName)
    }

    /// Verifies that the server accepts the login and that `remotePath` exists.
    public func testConnection() async throws {
        try await withSession { _ in "cd \(try Self.quote(remoteDirectory))" }
    }

    // MARK: - Session

    /// Runs one sftp batch command. `command` receives a private temporary directory
    /// that lives until sftp exits.
    private func withSession(_ command: (URL) throws -> String) async throws {
        let session = FileManager.default.temporaryDirectory
            .appendingPathComponent("reticle_sftp_\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(
            at: session, withIntermediateDirectories: false, attributes: [.posixPermissions: 0o700])
        defer { try? FileManager.default.removeItem(at: session) }

        let batch = session.appendingPathComponent("batch")
        try Self.writePrivate(Data((try command(session) + "\n").utf8), to: batch)

        var environment = ProcessInfo.processInfo.environment
        if !config.password.isEmpty {
            let secret = session.appendingPathComponent("secret")
            let askpass = session.appendingPathComponent("askpass")
            try Self.writePrivate(Data((config.password + "\n").utf8), to: secret)
            try Self.writePrivate(Data("#!/bin/sh\nexec /bin/cat \"${0%/*}/secret\"\n".utf8),
                                  to: askpass, permissions: 0o700)
            environment["SSH_ASKPASS"] = askpass.path
            environment["SSH_ASKPASS_REQUIRE"] = "force"
        }

        var hostKeyCommand: URL?
        if !config.hostKeySHA256.isEmpty {
            let script = session.appendingPathComponent("hostkey")
            try Self.writePrivate(Data(try hostKeyScript().utf8), to: script, permissions: 0o700)
            hostKeyCommand = script
        }

        let result = try await Self.run(
            "/usr/bin/sftp", arguments: arguments(batch: batch, hostKeyCommand: hostKeyCommand),
            environment: environment)
        // Servers may print banners to stderr, so only the exit status decides.
        guard result.status == 0 else {
            throw SFTPError.from(message: result.errorOutput, host: config.host)
        }
    }

    // MARK: - Command line

    func arguments(batch: URL, hostKeyCommand: URL?) -> [String] {
        // ssh keeps the first value it sees for an option, so these win over both
        // ~/.ssh/config and the BatchMode=yes that sftp adds for -b.
        var options = [
            "BatchMode=\(config.password.isEmpty ? "yes" : "no")",
            "StrictHostKeyChecking=yes",
            "UpdateHostKeys=no",
            // A shared connection would skip the host key check.
            "ControlPath=none",
            "ConnectTimeout=15",
            "NumberOfPasswordPrompts=1",
            "LogLevel=ERROR",
        ]
        if let hostKeyCommand {
            options += [
                "UserKnownHostsFile=/dev/null",
                "GlobalKnownHostsFile=/dev/null",
                "VerifyHostKeyDNS=no",
                "KnownHostsCommand=\(hostKeyCommand.path) %f %H %t %K",
            ]
        }

        var args: [String] = []
        if !config.privateKeyPath.isEmpty {
            // Key only: the passphrase must never be offered to the server as a password.
            options += ["IdentitiesOnly=yes", "PreferredAuthentications=publickey"]
            args += ["-i", (config.privateKeyPath as NSString).expandingTildeInPath]
        } else if !config.password.isEmpty {
            options += ["PubkeyAuthentication=no", "PreferredAuthentications=password,keyboard-interactive"]
        }
        if !config.username.isEmpty { options.append("User=\(config.username)") }

        args += options.flatMap { ["-o", $0] }
        args += ["-P", String(config.port), "-b", batch.path, "--"]
        // A bare IPv6 address would be read as host:path.
        let isBareIPv6 = config.host.contains(":") && !config.host.hasPrefix("[")
        args.append(isBareIPv6 ? "[\(config.host)]" : config.host)
        return args
    }

    /// ssh runs this with the fingerprint, host, type and key the server presented and
    /// trusts the known_hosts line it prints, which only happens for the pinned key.
    func hostKeyScript() throws -> String {
        let pin = config.hostKeySHA256
        let base64 = CharacterSet(charactersIn: "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/")
        guard pin.unicodeScalars.allSatisfy(base64.contains) else { throw SFTPError.invalidFingerprint }
        return "#!/bin/sh\n[ \"$1\" = 'SHA256:\(pin)' ] && echo \"$2 $3 $4\"\nexit 0\n"
    }

    /// `remotePath` as sftp expects it: relative to the login directory for "~/".
    var remoteDirectory: String {
        for prefix in ["~/", "/~/"] where config.remotePath.hasPrefix(prefix) {
            return "./" + config.remotePath.dropFirst(prefix.count)
        }
        return config.remotePath
    }

    /// Quotes a path for an sftp batch file, which holds one command per line.
    static func quote(_ path: String) throws -> String {
        guard path.rangeOfCharacter(from: .newlines) == nil else {
            throw SFTPError.transferFailed("The remote path contains a line break.")
        }
        let escaped = path.replacingOccurrences(of: "\\", with: "\\\\")
            .replacingOccurrences(of: "\"", with: "\\\"")
        return "\"\(escaped)\""
    }

    // MARK: - Helpers

    /// Creates a file that only the current user can read, with those permissions from the start.
    private static func writePrivate(_ data: Data, to url: URL, permissions: Int = 0o600) throws {
        guard FileManager.default.createFile(
            atPath: url.path, contents: data, attributes: [.posixPermissions: permissions])
        else { throw SFTPError.transferFailed("Could not write a temporary file.") }
    }

    private static func run(_ executable: String, arguments: [String],
                            environment: [String: String]) async throws -> (status: Int32, errorOutput: String) {
        try await withCheckedThrowingContinuation { continuation in
            let proc = Process()
            proc.executableURL = URL(fileURLWithPath: executable)
            proc.arguments = arguments
            proc.environment = environment
            proc.standardInput = FileHandle.nullDevice
            proc.standardOutput = FileHandle.nullDevice
            let stderrPipe = Pipe()
            proc.standardError = stderrPipe

            proc.terminationHandler = { finished in
                let err = String(data: stderrPipe.fileHandleForReading.readDataToEndOfFile(), encoding: .utf8) ?? ""
                continuation.resume(returning: (
                    finished.terminationStatus,
                    err.replacingOccurrences(of: "\r\n", with: "\n")
                        .trimmingCharacters(in: .whitespacesAndNewlines)))
            }
            do {
                try proc.run()
            } catch {
                proc.terminationHandler = nil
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
    case invalidFingerprint

    /// OpenSSH refuses an unknown or changed key with "Host key verification failed."
    static func from(message: String, host: String) -> SFTPError {
        if message.localizedCaseInsensitiveContains("host key verification failed") {
            return .hostKeyNotTrusted(host: host, detail: message)
        }
        return .transferFailed(message.isEmpty ? "sftp exited without an error message." : message)
    }

    public var errorDescription: String? {
        switch self {
        case .imageEncodingFailed:      return "Failed to encode image as PNG for SFTP upload."
        case .transferFailed(let msg):  return "SFTP transfer failed: \(msg)"
        case .invalidPublicURL(let u):  return "Could not form a valid URL from: \(u)"
        case .invalidFingerprint:
            return "The SFTP host key in Settings is not a SHA256 fingerprint. It should look like SHA256:AbC…"
        case .hostKeyNotTrusted(let host, _):
            return "Reticle could not verify the SFTP server \(host): its host key is not in "
                + "~/.ssh/known_hosts or does not match the fingerprint in Settings. For a new server, "
                + "connect once with `ssh` in Terminal or paste its SHA256 fingerprint in Settings → Pipeline. "
                + "If the key changed unexpectedly, someone may be impersonating the server."
        }
    }
}
