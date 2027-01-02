import CoreGraphics
import Foundation
import ImageIO

// MARK: - Payload

/// The bytes handed to an uploader, plus the metadata a destination needs to
/// name and type them.  Uploaders are file-oriented rather than image-oriented
/// so the same destinations serve captures, recordings, clipboard contents and
/// arbitrary files dropped on the app — the way ShareX's destinations do.
public struct UploadPayload: Sendable {
    public var data: Data
    /// Filename as it should appear remotely, e.g. "screenshot.png".
    public var filename: String
    /// MIME type, e.g. "image/png".
    public var contentType: String

    public init(data: Data, filename: String, contentType: String) {
        self.data = data
        self.filename = filename
        self.contentType = contentType
    }

    /// True when the payload is an image the image-only destinations can take.
    public var isImage: Bool { contentType.hasPrefix("image/") }
}

// MARK: - Result

/// What a destination returns once the bytes are stored.
public struct UploadResult: Sendable {
    /// The public link to the uploaded file.
    public var url: URL
    /// Link that deletes the upload again, when the destination returns one.
    public var deletionURL: URL?
    /// Link to a server-side thumbnail, when the destination returns one.
    public var thumbnailURL: URL?
    /// Human-readable destination name, for history and notifications.
    public var destination: String

    public init(url: URL, deletionURL: URL? = nil, thumbnailURL: URL? = nil, destination: String = "") {
        self.url = url
        self.deletionURL = deletionURL
        self.thumbnailURL = thumbnailURL
        self.destination = destination
    }
}

// MARK: - Uploader

/// Common interface for all upload destinations.
public protocol Uploader: Sendable {
    /// Name shown in menus, history entries and error messages.
    var displayName: String { get }
    /// Uploads arbitrary file bytes and returns the resulting links.
    /// - Parameter progress: called as bytes go out, where the destination can
    ///   report it; destinations that cannot stay silent and the UI shows an
    ///   indeterminate state.
    func upload(_ payload: UploadPayload, progress: UploadProgressHandler?) async throws -> UploadResult
}

public extension Uploader {
    /// Uploads without caring about progress.
    func upload(_ payload: UploadPayload) async throws -> UploadResult {
        try await upload(payload, progress: nil)
    }

    /// Convenience: encodes a `CGImage` as PNG and uploads it.
    func upload(
        _ image: CGImage,
        filename: String = "screenshot.png",
        progress: UploadProgressHandler? = nil
    ) async throws -> UploadResult {
        guard let data = ImageEncoding.pngData(from: image) else {
            throw UploadError.encodingFailed
        }
        return try await upload(
            UploadPayload(data: data, filename: filename, contentType: "image/png"), progress: progress)
    }
}

// MARK: - Image encoding

/// Shared PNG encoder — every destination used to carry its own copy.
public enum ImageEncoding {
    public static func pngData(from image: CGImage) -> Data? {
        let mutable = NSMutableData()
        guard let dest = CGImageDestinationCreateWithData(mutable, "public.png" as CFString, 1, nil) else {
            return nil
        }
        CGImageDestinationAddImage(dest, image, nil)
        guard CGImageDestinationFinalize(dest) else { return nil }
        return mutable as Data
    }

    /// Encodes away from the caller's actor. A full Retina screen takes long enough
    /// to be felt when the main thread waits for it.
    public static func pngDataInBackground(from image: CGImage) async -> Data? {
        await Task.detached(priority: .userInitiated) { pngData(from: image) }.value
    }

    /// MIME type guessed from a file extension, defaulting to octet-stream.
    public static func mimeType(forPathExtension ext: String) -> String {
        switch ext.lowercased() {
        case "png":          return "image/png"
        case "jpg", "jpeg":  return "image/jpeg"
        case "gif":          return "image/gif"
        case "webp":         return "image/webp"
        case "tif", "tiff":  return "image/tiff"
        case "heic":         return "image/heic"
        case "bmp":          return "image/bmp"
        case "svg":          return "image/svg+xml"
        case "pdf":          return "application/pdf"
        case "mp4":          return "video/mp4"
        case "mov":          return "video/quicktime"
        case "webm":         return "video/webm"
        case "txt", "log":   return "text/plain"
        case "json":         return "application/json"
        case "zip":          return "application/zip"
        default:             return "application/octet-stream"
        }
    }
}

// MARK: - Errors

public enum UploadError: Error {
    case encodingFailed
    case networkError(underlying: Error)
    case serverError(statusCode: Int, body: String)
    /// A value typed into Settings cannot produce a valid request — a bucket
    /// name, a region, or a public URL template.  Distinct from a server error
    /// because nothing was sent and retrying will not help.
    case invalidConfiguration(String)
    /// The destination only takes images and the payload is something else.
    case unsupportedPayload(String)
}

extension UploadError {
    /// Wraps a transport failure, keeping a cancellation recognisable as one.
    /// `URLSession` reports it as `URLError.cancelled`, not `CancellationError`.
    static func from(_ error: Error) -> Error {
        if error is CancellationError || (error as? URLError)?.code == .cancelled {
            return CancellationError()
        }
        return UploadError.networkError(underlying: error)
    }
}

extension UploadError: LocalizedError {
    public var errorDescription: String? {
        switch self {
        case .encodingFailed:
            return "Could not encode the screenshot for upload."
        case .networkError(let underlying):
            return "Upload failed: \(underlying.localizedDescription)"
        case .serverError(let statusCode, let body):
            return body.isEmpty
                ? "The server rejected the upload (HTTP \(statusCode))."
                : "The server rejected the upload (HTTP \(statusCode)): \(body)"
        case .invalidConfiguration(let detail):
            return "Upload settings are not valid: \(detail)"
        case .unsupportedPayload(let detail):
            return detail
        }
    }
}
