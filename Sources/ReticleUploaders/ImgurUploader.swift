import CoreGraphics
import Foundation

/// Uploads a file to Imgur (anonymous upload, no OAuth required).
///
/// Requires a valid Imgur Client ID from https://api.imgur.com/oauth2/addclient
/// Use your own Client ID — the bundled default is for development only.
public struct ImgurUploader: Uploader, Sendable {
    public let clientID: String

    public init(clientID: String) {
        self.clientID = clientID
    }

    public var displayName: String { "Imgur" }

    // MARK: - Uploader

    // swiftlint:disable:next force_unwrapping
    private static let endpoint = URL(string: "https://api.imgur.com/3/image")!

    public func upload(_ payload: UploadPayload) async throws -> UploadResult {
        guard payload.isImage else {
            throw UploadError.unsupportedPayload("Imgur only accepts images — \(payload.filename) is not one.")
        }

        var request = URLRequest(url: Self.endpoint)
        request.httpMethod = "POST"
        request.setValue("Client-ID \(clientID)", forHTTPHeaderField: "Authorization")

        let boundary = "Boundary-\(UUID().uuidString)"
        request.setValue("multipart/form-data; boundary=\(boundary)", forHTTPHeaderField: "Content-Type")
        request.httpBody = MultipartBody.build(
            boundary: boundary,
            fields: [:],
            file: MultipartBody.File(
                field: "image",
                filename: payload.filename,
                contentType: payload.contentType,
                data: payload.data))

        let (data, response): (Data, URLResponse)
        do {
            (data, response) = try await URLSession.shared.data(for: request)
        } catch {
            throw UploadError.networkError(underlying: error)
        }

        guard let http = response as? HTTPURLResponse else {
            throw UploadError.networkError(underlying: URLError(.badServerResponse))
        }
        guard (200..<300).contains(http.statusCode) else {
            let body = String(data: data, encoding: .utf8) ?? ""
            throw UploadError.serverError(statusCode: http.statusCode, body: body)
        }

        // Parse: { "data": { "link": "…", "deletehash": "…" }, "success": true }
        guard let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let dataDict = json["data"] as? [String: Any],
              let link = dataDict["link"] as? String,
              let url = URL(string: link) else {
            throw UploadError.serverError(
                statusCode: http.statusCode,
                body: "Imgur did not return an image link.")
        }

        let deletion = (dataDict["deletehash"] as? String)
            .flatMap { URL(string: "https://imgur.com/delete/\($0)") }

        return UploadResult(url: url, deletionURL: deletion, destination: displayName)
    }
}
