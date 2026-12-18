import Foundation

/// Reports upload progress as a fraction between 0 and 1.
public typealias UploadProgressHandler = @Sendable (Double) -> Void

/// Sends a request body and reports how much of it has gone out.
///
/// `URLSession.data(for:)` gives no progress at all, which is why uploads used
/// to be a silent pause with no way to tell a slow link from a hung one.  A
/// task-scoped delegate turns that into a real percentage.
public enum UploadTransport {

    /// Uploads `body` with `request` and returns the response.
    /// - Parameter progress: called on an arbitrary queue as bytes go out.
    public static func send(
        _ request: URLRequest,
        body: Data,
        progress: UploadProgressHandler? = nil
    ) async throws -> (Data, HTTPURLResponse) {
        let delegate = progress.map { ProgressDelegate(onProgress: $0) }

        let data: Data
        let response: URLResponse
        do {
            (data, response) = try await URLSession.shared.upload(
                for: request, from: body, delegate: delegate)
        } catch {
            throw UploadError.networkError(underlying: error)
        }

        guard let http = response as? HTTPURLResponse else {
            throw UploadError.networkError(underlying: URLError(.badServerResponse))
        }
        return (data, http)
    }
}

// MARK: - Progress delegate

/// Task-scoped delegate; URLSession holds it until the task completes.
private final class ProgressDelegate: NSObject, URLSessionTaskDelegate, @unchecked Sendable {
    private let onProgress: UploadProgressHandler

    init(onProgress: @escaping UploadProgressHandler) {
        self.onProgress = onProgress
    }

    func urlSession(
        _ session: URLSession,
        task: URLSessionTask,
        didSendBodyData bytesSent: Int64,
        totalBytesSent: Int64,
        totalBytesExpectedToSend: Int64
    ) {
        guard totalBytesExpectedToSend > 0 else { return }
        let fraction = Double(totalBytesSent) / Double(totalBytesExpectedToSend)
        onProgress(min(max(fraction, 0), 1))
    }
}
