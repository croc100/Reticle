import CoreGraphics
import Foundation

/// Uploads a file to any HTTP endpoint, driven by the same description ShareX
/// custom uploaders use.
///
/// Supports multipart/form-data, raw binary bodies, form-urlencoded bodies and
/// bodyless requests, with extra form arguments, query parameters and headers.
/// The public link, thumbnail and deletion link are pulled out of the response
/// with ``ResponseTemplate``, so a `.sxcu` file written for ShareX works here
/// unchanged — see ``ShareXUploaderConfig``.
///
/// This covers a huge range of destinations:
///  - Discord webhooks  (field: "file", URL: "{json:attachments.0.proxy_url}")
///  - Cloudinary        (field: "file", URL: "{json:secure_url}")
///  - GitHub Gist / raw upload services
///  - Custom self-hosted upload servers
public struct CustomHTTPUploader: Uploader, Sendable {

    // MARK: - Body type

    public enum BodyType: String, Sendable, Codable {
        /// No request body; arguments are sent as query parameters.
        case none
        /// multipart/form-data with the file and any arguments.
        case multipartFormData
        /// application/x-www-form-urlencoded with the arguments only.
        case formURLEncoded
        /// The raw file bytes as the whole body.
        case binary
    }

    // MARK: - Configuration

    public struct Config: Sendable {
        /// Destination name, shown in history and error messages.
        public var name: String
        /// HTTP method ("POST" or "PUT").  Defaults to POST.
        public var method: String
        /// Full endpoint URL, e.g. "https://example.com/upload"
        public var url: String
        /// Query-string parameters appended to the endpoint.
        public var parameters: [String: String]
        /// Additional HTTP headers (e.g. Authorization: Bearer …).
        public var headers: [String: String]
        /// How the request body is encoded.
        public var body: BodyType
        /// Extra form fields sent alongside the file.
        public var arguments: [String: String]
        /// Form field name for the file in a multipart request.
        public var fileFormField: String
        /// Filename override in the multipart Content-Disposition.
        /// Empty means the payload's own filename is used.
        public var filename: String
        /// Where the public link lives in the response (ShareX template syntax,
        /// or a bare JSON dot-path).  Empty means the body *is* the URL.
        public var urlTemplate: String
        /// Where a server-side thumbnail link lives, if any.
        public var thumbnailURLTemplate: String
        /// Where the deletion link lives, if any.
        public var deletionURLTemplate: String
        /// Where an error message lives, used when the server rejects the upload.
        public var errorMessageTemplate: String

        public init(
            name: String = "Custom HTTP",
            method: String = "POST",
            url: String,
            parameters: [String: String] = [:],
            headers: [String: String] = [:],
            body: BodyType = .multipartFormData,
            arguments: [String: String] = [:],
            fileFormField: String = "file",
            filename: String = "",
            urlTemplate: String = "",
            thumbnailURLTemplate: String = "",
            deletionURLTemplate: String = "",
            errorMessageTemplate: String = ""
        ) {
            self.name = name
            self.method = method
            self.url = url
            self.parameters = parameters
            self.headers = headers
            self.body = body
            self.arguments = arguments
            self.fileFormField = fileFormField
            self.filename = filename
            self.urlTemplate = urlTemplate
            self.thumbnailURLTemplate = thumbnailURLTemplate
            self.deletionURLTemplate = deletionURLTemplate
            self.errorMessageTemplate = errorMessageTemplate
        }

        /// Compatibility initialiser for Reticle's own settings fields, which
        /// describe the response with a bare JSON dot-path.
        public init(
            method: String,
            url: String,
            fileFormField: String,
            filename: String = "",
            responseURLPath: String,
            headers: [String: String]
        ) {
            self.init(
                method: method,
                url: url,
                headers: headers,
                body: fileFormField.isEmpty ? .binary : .multipartFormData,
                fileFormField: fileFormField,
                filename: filename,
                urlTemplate: responseURLPath)
        }
    }

    public let config: Config

    public init(config: Config) {
        self.config = config
    }

    public var displayName: String { config.name.isEmpty ? "Custom HTTP" : config.name }

    // MARK: - Uploader

    public func upload(_ payload: UploadPayload) async throws -> UploadResult {
        let filename = config.filename.isEmpty ? payload.filename : config.filename
        let request = try buildRequest(payload: payload, filename: filename)

        let (data, response): (Data, URLResponse)
        do {
            (data, response) = try await URLSession.shared.data(for: request)
        } catch {
            throw UploadError.networkError(underlying: error)
        }

        guard let http = response as? HTTPURLResponse else {
            throw UploadError.networkError(underlying: URLError(.badServerResponse))
        }

        let context = ResponseTemplate.Context(
            body: data, headers: Self.headerFields(of: http), filename: filename)

        guard (200..<300).contains(http.statusCode) else {
            let detail = (try? ResponseTemplate.resolve(config.errorMessageTemplate, context: context))
                ?? String(data: data, encoding: .utf8) ?? ""
            throw UploadError.serverError(statusCode: http.statusCode, body: detail)
        }

        return UploadResult(
            url: try ResponseTemplate.resolveURL(config.urlTemplate, context: context),
            deletionURL: ResponseTemplate.resolveOptionalURL(config.deletionURLTemplate, context: context),
            thumbnailURL: ResponseTemplate.resolveOptionalURL(config.thumbnailURLTemplate, context: context),
            destination: displayName)
    }

    // MARK: - Request building

    func buildRequest(payload: UploadPayload, filename: String) throws -> URLRequest {
        let substitutions = ["filename": filename]
        var parameters = config.parameters.mapValues { Self.substitute($0, with: substitutions) }
        if config.body == .none {
            // A bodyless request still has to carry its arguments somewhere.
            for (key, value) in config.arguments {
                parameters[key] = Self.substitute(value, with: substitutions)
            }
        }

        guard let endpoint = Self.endpointURL(
            Self.substitute(config.url, with: substitutions), parameters: parameters)
        else {
            throw UploadError.invalidConfiguration("'\(config.url)' is not a valid upload URL.")
        }

        var request = URLRequest(url: endpoint)
        request.httpMethod = config.method.isEmpty ? "POST" : config.method.uppercased()
        for (name, value) in config.headers {
            request.setValue(Self.substitute(value, with: substitutions), forHTTPHeaderField: name)
        }

        let arguments = config.arguments.mapValues { Self.substitute($0, with: substitutions) }
        switch config.body {
        case .none:
            break
        case .binary:
            request.setValue(payload.contentType, forHTTPHeaderField: "Content-Type")
            request.httpBody = payload.data
        case .formURLEncoded:
            request.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
            request.httpBody = Data(Self.formURLEncodedBody(arguments).utf8)
        case .multipartFormData:
            let boundary = "Boundary-\(UUID().uuidString)"
            request.setValue("multipart/form-data; boundary=\(boundary)", forHTTPHeaderField: "Content-Type")
            request.httpBody = MultipartBody.build(
                boundary: boundary,
                fields: arguments,
                file: config.fileFormField.isEmpty ? nil : MultipartBody.File(
                    field: config.fileFormField,
                    filename: filename,
                    contentType: payload.contentType,
                    data: payload.data))
        }
        return request
    }

    /// Appends `parameters` to `base` as a query string, keeping any query the
    /// endpoint already carries.
    static func endpointURL(_ base: String, parameters: [String: String]) -> URL? {
        guard !base.isEmpty, var components = URLComponents(string: base), components.scheme != nil else {
            return nil
        }
        if !parameters.isEmpty {
            var items = components.queryItems ?? []
            items.append(contentsOf: parameters.map { URLQueryItem(name: $0.key, value: $0.value) }
                .sorted { $0.name < $1.name })
            components.queryItems = items
        }
        return components.url
    }

    static func formURLEncodedBody(_ fields: [String: String]) -> String {
        var allowed = CharacterSet.alphanumerics
        allowed.insert(charactersIn: "-._~")
        return fields
            .sorted { $0.key < $1.key }
            .map { key, value in
                let name  = key.addingPercentEncoding(withAllowedCharacters: allowed) ?? key
                let encoded = value.addingPercentEncoding(withAllowedCharacters: allowed) ?? value
                return "\(name)=\(encoded)"
            }
            .joined(separator: "&")
    }

    /// Replaces `{key}` placeholders in a request value.
    static func substitute(_ template: String, with values: [String: String]) -> String {
        guard template.contains("{") else { return template }
        var result = template
        for (key, value) in values {
            result = result.replacingOccurrences(of: "{\(key)}", with: value)
        }
        return result
    }

    private static func headerFields(of response: HTTPURLResponse) -> [String: String] {
        var headers: [String: String] = [:]
        for (key, value) in response.allHeaderFields {
            if let name = key as? String { headers[name] = String(describing: value) }
        }
        return headers
    }

    // MARK: - Response parsing (legacy entry point)

    /// Extracts a URL string from `data` using a dot-notation `path`.
    /// Kept as the narrow, well-tested door into ``ResponseTemplate``.
    static func extractURL(from data: Data, path: String) throws -> URL {
        try ResponseTemplate.resolveURL(path, context: ResponseTemplate.Context(body: data))
    }
}
