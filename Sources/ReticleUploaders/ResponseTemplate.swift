import Foundation

/// Resolves ShareX-style response templates against an upload response.
///
/// ShareX custom uploaders describe where the public link lives in the server
/// response with a small template language, and `.sxcu` files in the wild are
/// written in it:
///
/// ```
/// {json:data.url}        — JSON path (dot or bracket notation, $. prefix allowed)
/// {response}             — the whole response body
/// {header:Location}      — a response header
/// {filename}             — the filename that was uploaded
/// $json:data.url$        — the legacy ShareX syntax, same meaning
/// ```
///
/// Anything outside a placeholder is literal, so `https://cdn.example/{json:key}`
/// works the way a user expects.  A template with no placeholder at all is read
/// as a bare JSON path, which is what Reticle's own settings field has always
/// been — so existing configurations keep working.
public enum ResponseTemplate {

    // MARK: - Context

    public struct Context: Sendable {
        public var body: Data
        public var headers: [String: String]
        public var filename: String

        public init(body: Data, headers: [String: String] = [:], filename: String = "") {
            self.body = body
            self.headers = headers
            self.filename = filename
        }

        var bodyText: String {
            (String(data: body, encoding: .utf8) ?? "")
                .trimmingCharacters(in: .whitespacesAndNewlines)
        }
    }

    // MARK: - Resolution

    /// Expands every placeholder in `template`.  An empty template resolves to
    /// the whole response body.
    public static func resolve(_ template: String, context: Context) throws -> String {
        let trimmed = template.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return context.bodyText }

        // No placeholder syntax at all → a bare JSON path (Reticle's own format).
        if !trimmed.contains("{"), !trimmed.contains("$") {
            return try jsonString(path: trimmed, data: context.body)
        }

        var output = normalizingLegacySyntax(trimmed)
        for placeholder in placeholders(in: output) {
            let value = try expand(placeholder, context: context)
            output = output.replacingOccurrences(of: "{\(placeholder)}", with: value)
        }
        return output.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// Resolves `template` and parses the result as a URL.
    /// Returns nil when the template is empty *and* no body is available, or
    /// when the resolved text is empty — callers treat that as "not provided".
    public static func resolveOptionalURL(_ template: String, context: Context) -> URL? {
        guard !template.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
              let text = try? resolve(template, context: context),
              !text.isEmpty,
              let url = URL(string: text),
              url.scheme != nil
        else { return nil }
        return url
    }

    /// Resolves `template` and parses the result as a URL, throwing when the
    /// response does not actually contain one.
    public static func resolveURL(_ template: String, context: Context) throws -> URL {
        let text = try resolve(template, context: context)
        guard let url = URL(string: text), url.scheme != nil else {
            throw UploadError.serverError(
                statusCode: 0,
                body: text.isEmpty ? "The response contained no URL." : "Response is not a URL: \(text)")
        }
        return url
    }

    // MARK: - Placeholders

    /// `$json:a.b$` → `{json:a.b}`, so both ShareX generations parse the same way.
    private static func normalizingLegacySyntax(_ template: String) -> String {
        guard template.contains("$") else { return template }
        var result = ""
        var inside = false
        var buffer = ""
        for character in template {
            if character == "$" {
                if inside {
                    result += "{\(buffer)}"
                    buffer = ""
                }
                inside.toggle()
            } else if inside {
                buffer.append(character)
            } else {
                result.append(character)
            }
        }
        // Unbalanced '$' — keep what was typed rather than silently dropping it.
        if inside { result += "$" + buffer }
        return result
    }

    /// Every `{…}` placeholder body, in order of appearance.
    private static func placeholders(in template: String) -> [String] {
        var found: [String] = []
        var buffer: String?
        for character in template {
            switch character {
            case "{":  buffer = ""
            case "}":
                if let value = buffer, !value.isEmpty { found.append(value) }
                buffer = nil
            default:   buffer?.append(character)
            }
        }
        return found
    }

    private static func expand(_ placeholder: String, context: Context) throws -> String {
        let parts = placeholder.split(separator: ":", maxSplits: 1, omittingEmptySubsequences: false)
        let name = parts[0].lowercased()
        let argument = parts.count > 1 ? String(parts[1]) : ""

        switch name {
        case "response", "output":
            return context.bodyText
        case "json":
            return try jsonString(path: argument, data: context.body)
        case "header":
            let match = context.headers.first { $0.key.caseInsensitiveCompare(argument) == .orderedSame }
            guard let value = match?.value else {
                throw UploadError.serverError(statusCode: 0, body: "Response has no '\(argument)' header")
            }
            return value
        case "filename":
            return context.filename
        default:
            throw UploadError.invalidConfiguration("Unsupported response placeholder '{\(placeholder)}'")
        }
    }

    // MARK: - JSON paths

    /// Reads a string out of a JSON body with dot/bracket notation.
    ///
    /// Accepts `data.url`, `$.data.url`, `files[0].url` and `files.0.url`.
    public static func jsonString(path: String, data: Data) throws -> String {
        guard let json = try? JSONSerialization.jsonObject(with: data) else {
            let body = String(data: data, encoding: .utf8) ?? ""
            throw UploadError.serverError(statusCode: 0, body: "JSON parse failed: \(body)")
        }

        var current: Any = json
        for component in components(of: path) {
            if let dict = current as? [String: Any], let next = dict[component] {
                current = next
            } else if let array = current as? [Any], let index = Int(component),
                      index >= 0, index < array.count {
                current = array[index]
            } else {
                throw UploadError.serverError(
                    statusCode: 0, body: "JSON path '\(path)' not found at '\(component)'")
            }
        }

        switch current {
        case let string as String: return string
        case let number as NSNumber: return number.stringValue
        default:
            throw UploadError.serverError(
                statusCode: 0, body: "Value at JSON path '\(path)' is not a string")
        }
    }

    /// Splits `files[0].url` / `$.files.0.url` into ["files", "0", "url"].
    static func components(of path: String) -> [String] {
        var normalized = path.trimmingCharacters(in: .whitespaces)
        if normalized.hasPrefix("$.") { normalized.removeFirst(2) }
        else if normalized.hasPrefix("$") { normalized.removeFirst() }
        normalized = normalized
            .replacingOccurrences(of: "[", with: ".")
            .replacingOccurrences(of: "]", with: "")
        return normalized.components(separatedBy: ".").filter { !$0.isEmpty }
    }
}
