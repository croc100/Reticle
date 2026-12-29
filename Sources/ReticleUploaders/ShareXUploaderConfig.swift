import Foundation

/// Reads ShareX custom-uploader files (`.sxcu`) into a ``CustomHTTPUploader.Config``.
///
/// ShareX's ecosystem has thousands of ready-made `.sxcu` files, and the format
/// is the closest thing screenshot tools have to a portable destination
/// description.  Parsing it means a user who already configured ShareX — or who
/// grabbed a config from their host's docs — is one import away from uploading.
///
/// Keys are matched case-insensitively because hand-written files in the wild
/// disagree with ShareX's own PascalCase.  Both the modern (`Body`,
/// `RequestMethod`) and legacy (`RequestType`, `ResponseType`) spellings are
/// understood.
public enum ShareXUploaderConfig {

    // MARK: - Public API

    public static func parse(data: Data) throws -> CustomHTTPUploader.Config {
        guard let object = try? JSONSerialization.jsonObject(with: data),
              let root = object as? [String: Any] else {
            throw UploadError.invalidConfiguration("This is not a valid .sxcu file (expected a JSON object).")
        }
        return try parse(object: root)
    }

    public static func parse(json: String) throws -> CustomHTTPUploader.Config {
        try parse(data: Data(json.utf8))
    }

    public static func parse(contentsOf url: URL) throws -> CustomHTTPUploader.Config {
        try parse(data: try Data(contentsOf: url))
    }

    // MARK: - Parsing

    static func parse(object root: [String: Any]) throws -> CustomHTTPUploader.Config {
        let requestURL = string(root, "RequestURL") ?? string(root, "RequestUrl") ?? ""
        guard !requestURL.isEmpty else {
            throw UploadError.invalidConfiguration("The .sxcu file has no RequestURL.")
        }

        let fileFormName = string(root, "FileFormName") ?? ""
        let body = try bodyType(root, fileFormName: fileFormName)

        return CustomHTTPUploader.Config(
            name: string(root, "Name") ?? URL(string: requestURL)?.host ?? "Custom HTTP",
            method: (string(root, "RequestMethod") ?? string(root, "RequestType") ?? "POST").uppercased(),
            url: requestURL,
            parameters: dictionary(root, "Parameters"),
            headers: dictionary(root, "Headers"),
            body: body,
            arguments: dictionary(root, "Arguments"),
            fileFormField: fileFormName,
            urlTemplate: urlTemplate(root),
            thumbnailURLTemplate: string(root, "ThumbnailURL") ?? "",
            deletionURLTemplate: string(root, "DeletionURL") ?? "",
            errorMessageTemplate: string(root, "ErrorMessage") ?? "")
    }

    /// `Body` in modern files; inferred from `FileFormName` in legacy ones,
    /// which had no body field at all.
    private static func bodyType(_ root: [String: Any], fileFormName: String) throws -> CustomHTTPUploader.BodyType {
        guard let raw = string(root, "Body")?.replacingOccurrences(of: " ", with: ""), !raw.isEmpty else {
            return fileFormName.isEmpty ? .binary : .multipartFormData
        }
        switch raw.lowercased() {
        case "multipartformdata": return .multipartFormData
        case "formurlencoded":    return .formURLEncoded
        case "binary":            return .binary
        case "none":              return .none
        case "json", "xml":
            throw UploadError.invalidConfiguration(
                "This .sxcu uses a \(raw) request body, which cannot carry a file upload.")
        default:
            throw UploadError.invalidConfiguration("Unsupported .sxcu request body '\(raw)'.")
        }
    }

    /// Where the public link comes from.  `URL` wins; otherwise a legacy
    /// `ResponseType` of RedirectionURL means "read the Location header", and
    /// `Text` means "the body is the URL".
    private static func urlTemplate(_ root: [String: Any]) -> String {
        if let template = string(root, "URL") ?? string(root, "Url"), !template.isEmpty {
            return template
        }
        switch (string(root, "ResponseType") ?? "").lowercased() {
        case "redirectionurl": return "{header:Location}"
        default:               return ""
        }
    }

    // MARK: - Lenient accessors

    private static func value(_ root: [String: Any], _ key: String) -> Any? {
        if let direct = root[key] { return direct }
        return root.first { $0.key.caseInsensitiveCompare(key) == .orderedSame }?.value
    }

    private static func string(_ root: [String: Any], _ key: String) -> String? {
        switch value(root, key) {
        case let text as String:  return text.isEmpty ? nil : text
        case let number as NSNumber: return number.stringValue
        default: return nil
        }
    }

    private static func dictionary(_ root: [String: Any], _ key: String) -> [String: String] {
        guard let raw = value(root, key) as? [String: Any] else { return [:] }
        var result: [String: String] = [:]
        for (name, item) in raw {
            switch item {
            case let text as String:     result[name] = text
            case let number as NSNumber: result[name] = number.stringValue
            default: continue
            }
        }
        return result
    }
}
