import Foundation

// MARK: - Protocol

/// Turns a long upload link into a short one, the way ShareX's URL shorteners do.
public protocol URLShortener: Sendable {
    var displayName: String { get }
    func shorten(_ url: URL) async throws -> URL
}

// MARK: - Service selection

/// The shortener services Reticle ships with.
public enum ShortenerService: String, CaseIterable, Sendable {
    case none
    case isgd
    case vgd
    case tinyURL
    case custom

    public var title: String {
        switch self {
        case .none:    return "None"
        case .isgd:    return "is.gd"
        case .vgd:     return "v.gd"
        case .tinyURL: return "TinyURL"
        case .custom:  return "Custom (HTTP)"
        }
    }

    /// Builds the matching shortener.  `.none` returns nil — nothing to do.
    public func makeShortener(
        customURLTemplate: String = "",
        customResponseTemplate: String = ""
    ) -> (any URLShortener)? {
        switch self {
        case .none:    return nil
        case .isgd:    return SimpleGETShortener.isgd
        case .vgd:     return SimpleGETShortener.vgd
        case .tinyURL: return SimpleGETShortener.tinyURL
        case .custom:
            guard !customURLTemplate.isEmpty else { return nil }
            return SimpleGETShortener(
                displayName: "Custom",
                template: customURLTemplate,
                responseTemplate: customResponseTemplate)
        }
    }
}

// MARK: - GET-based shorteners

/// A shortener driven by a single GET request.
///
/// `template` is the request URL with `{url}` standing for the percent-encoded
/// long link; `responseTemplate` is a ``ResponseTemplate`` describing where the
/// short link sits in the reply (empty = the body is the link).
public struct SimpleGETShortener: URLShortener, Sendable {
    public let displayName: String
    public let template: String
    public let responseTemplate: String

    public init(displayName: String, template: String, responseTemplate: String = "") {
        self.displayName = displayName
        self.template = template
        self.responseTemplate = responseTemplate
    }

    public static let isgd = SimpleGETShortener(
        displayName: "is.gd",
        template: "https://is.gd/create.php?format=json&url={url}",
        responseTemplate: "{json:shorturl}")

    public static let vgd = SimpleGETShortener(
        displayName: "v.gd",
        template: "https://v.gd/create.php?format=json&url={url}",
        responseTemplate: "{json:shorturl}")

    public static let tinyURL = SimpleGETShortener(
        displayName: "TinyURL",
        template: "https://tinyurl.com/api-create.php?url={url}")

    public func shorten(_ url: URL) async throws -> URL {
        let encoded = url.absoluteString
            .addingPercentEncoding(withAllowedCharacters: .alphanumerics.union(CharacterSet(charactersIn: "-._~")))
            ?? url.absoluteString
        let requestURL = template.replacingOccurrences(of: "{url}", with: encoded)

        guard let endpoint = URL(string: requestURL), endpoint.scheme != nil else {
            throw UploadError.invalidConfiguration("'\(template)' is not a valid shortener URL.")
        }

        let (data, response): (Data, URLResponse)
        do {
            (data, response) = try await URLSession.shared.data(from: endpoint)
        } catch {
            throw UploadError.networkError(underlying: error)
        }

        guard let http = response as? HTTPURLResponse else {
            throw UploadError.networkError(underlying: URLError(.badServerResponse))
        }
        guard (200..<300).contains(http.statusCode) else {
            throw UploadError.serverError(
                statusCode: http.statusCode,
                body: String(data: data, encoding: .utf8) ?? "")
        }

        return try ResponseTemplate.resolveURL(
            responseTemplate,
            context: ResponseTemplate.Context(body: data))
    }
}
