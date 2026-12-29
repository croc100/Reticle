import Foundation

/// Builds `multipart/form-data` request bodies.
public enum MultipartBody {

    public struct File: Sendable {
        public var field: String
        public var filename: String
        public var contentType: String
        public var data: Data

        public init(field: String, filename: String, contentType: String, data: Data) {
            self.field = field
            self.filename = filename
            self.contentType = contentType
            self.data = data
        }
    }

    /// Text fields first, then the file part — the order servers expect when
    /// they stream the request and need the metadata before the payload.
    public static func build(boundary: String, fields: [String: String], file: File?) -> Data {
        var body = Data()
        let crlf = "\r\n"

        for (name, value) in fields.sorted(by: { $0.key < $1.key }) {
            body.append(Data("--\(boundary)\(crlf)".utf8))
            body.append(Data("Content-Disposition: form-data; name=\"\(name)\"\(crlf)\(crlf)".utf8))
            body.append(Data("\(value)\(crlf)".utf8))
        }

        if let file {
            body.append(Data("--\(boundary)\(crlf)".utf8))
            body.append(Data(
                "Content-Disposition: form-data; name=\"\(file.field)\"; filename=\"\(file.filename)\"\(crlf)".utf8))
            body.append(Data("Content-Type: \(file.contentType)\(crlf)\(crlf)".utf8))
            body.append(file.data)
            body.append(Data(crlf.utf8))
        }

        body.append(Data("--\(boundary)--\(crlf)".utf8))
        return body
    }
}
