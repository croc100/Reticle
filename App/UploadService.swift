import AppKit
import Defaults
import Foundation
import ReticleCore
import ReticleUploaders
import UniformTypeIdentifiers
import UserNotifications

/// One place where every upload happens — captures, recordings, files dropped
/// on the drop zone, and whatever is on the clipboard.
///
/// Destinations are built from the after-capture options, so a workflow that
/// overrides its destinations and a manual "Upload File…" go through exactly
/// the same code: upload → optional shortener → link format → clipboard →
/// history → notification.
@MainActor
final class UploadService {

    static let shared = UploadService()
    private init() {}

    // MARK: - Destinations

    struct Destinations {
        var uploaders: [any Uploader] = []
        /// Human-readable reasons a selected destination could not be built.
        var problems: [String] = []
        var isEmpty: Bool { uploaders.isEmpty }
    }

    /// Builds the uploaders selected by `options`, reporting the ones whose
    /// settings are incomplete rather than silently skipping them.
    func destinations(for options: Set<AfterCaptureOption>) -> Destinations {
        var result = Destinations()

        if options.contains(.uploadToImgur) {
            let clientID = Defaults[.imgurClientID]
            if clientID.isEmpty {
                result.problems.append("Imgur Client ID not configured. Add it in Settings → Pipeline.")
            } else {
                result.uploaders.append(ImgurUploader(clientID: clientID))
            }
        }

        if options.contains(.uploadToS3) {
            if let uploader = s3Uploader() {
                result.uploaders.append(uploader)
            } else {
                result.problems.append(
                    "S3 not configured. Fill in bucket, access key, and secret in Settings → Pipeline.")
            }
        }

        if options.contains(.uploadCustomHTTP) {
            do {
                if let uploader = try customUploader() {
                    result.uploaders.append(uploader)
                } else {
                    result.problems.append("Custom HTTP URL not configured. Add it in Settings → Pipeline.")
                }
            } catch {
                result.problems.append(error.localizedDescription)
            }
        }

        if options.contains(.uploadToSFTP) {
            if let uploader = sftpUploader() {
                result.uploaders.append(uploader)
            } else {
                result.problems.append("SFTP host not configured. Add it in Settings → Pipeline.")
            }
        }

        return result
    }

    private func s3Uploader() -> S3Uploader? {
        let bucket = Defaults[.s3Bucket]
        let keyID  = Defaults[.s3AccessKeyID]
        let secret = Secrets.get(.s3SecretAccessKey)
        guard !bucket.isEmpty, !keyID.isEmpty, !secret.isEmpty else { return nil }
        return S3Uploader(config: S3Uploader.Config(
            bucket: bucket,
            region: Defaults[.s3Region].isEmpty ? "us-east-1" : Defaults[.s3Region],
            accessKeyID: keyID,
            secretAccessKey: secret,
            endpoint: Defaults[.s3Endpoint],
            keyPrefix: Defaults[.s3KeyPrefix],
            publicURLTemplate: Defaults[.s3PublicURLTemplate],
            pathStyle: Defaults[.s3PathStyle]))
    }

    private func sftpUploader() -> SFTPUploader? {
        let host = Defaults[.sftpHost]
        guard !host.isEmpty else { return nil }
        return SFTPUploader(config: SFTPUploader.Config(
            host: host,
            port: Defaults[.sftpPort],
            username: Defaults[.sftpUsername],
            password: Secrets.get(.sftpPassword),
            privateKeyPath: Defaults[.sftpPrivateKeyPath],
            remotePath: Defaults[.sftpRemotePath],
            publicBaseURL: Defaults[.sftpPublicURL],
            hostKeySHA256: Defaults[.sftpHostKeySHA256]))
    }

    /// The selected `.sxcu` destination, or the manual Custom HTTP fields when
    /// none is selected.  Throws when the stored `.sxcu` cannot be parsed.
    private func customUploader() throws -> CustomHTTPUploader? {
        let activeID = Defaults[.activeCustomUploaderID]
        if !activeID.isEmpty,
           let stored = Defaults[.customUploaders].first(where: { $0.id.uuidString == activeID }) {
            var config = try ShareXUploaderConfig.parse(json: Secrets.uploaderJSON(for: stored))
            if !stored.name.isEmpty { config.name = stored.name }
            return CustomHTTPUploader(config: config)
        }

        let endpoint = Defaults[.customHTTPURL]
        guard !endpoint.isEmpty else { return nil }
        return CustomHTTPUploader(config: CustomHTTPUploader.Config(
            method: Defaults[.customHTTPMethod],
            url: endpoint,
            fileFormField: Defaults[.customHTTPFileField],
            responseURLPath: Defaults[.customHTTPResponsePath],
            headers: Self.parseHeaders(Secrets.get(.customHTTPHeaders))))
    }

    /// Newline-separated "Key: Value" pairs as typed in Settings.
    static func parseHeaders(_ raw: String) -> [String: String] {
        var headers: [String: String] = [:]
        for line in raw.components(separatedBy: "\n") {
            let parts = line.components(separatedBy: ":").map { $0.trimmingCharacters(in: .whitespaces) }
            guard parts.count >= 2, !parts[0].isEmpty else { continue }
            headers[parts[0]] = parts[1...].joined(separator: ":")
        }
        return headers
    }

    // MARK: - Uploading

    /// Sends `payload` to every destination selected by `options`.
    /// - Parameters:
    ///   - historyID: history entry to stamp the resulting link onto, if any.
    ///   - notifyOnSuccess: post a desktop notification when the link is ready —
    ///     used by manual uploads, where there is no capture notification.
    func upload(
        _ payload: UploadPayload,
        options: Set<AfterCaptureOption>,
        historyID: UUID? = nil,
        notifyOnSuccess: Bool = false
    ) {
        for uploader in readyUploaders(for: options) {
            send(payload, to: uploader, options: options, historyID: historyID, notify: notifyOnSuccess)
        }
    }

    /// The destinations that can be used, after reporting the ones that cannot.
    private func readyUploaders(for options: Set<AfterCaptureOption>) -> [any Uploader] {
        let built = destinations(for: options)
        for problem in built.problems { report(problem) }
        return built.uploaders
    }

    /// One destination, one activity row: progress while it runs, a link or a
    /// reason when it ends, cancellable and retryable throughout.
    private func send(
        _ payload: UploadPayload,
        to uploader: any Uploader,
        options: Set<AfterCaptureOption>,
        historyID: UUID?,
        notify: Bool
    ) {
        let activity = UploadActivityCenter.shared
        let id = activity.begin(
            filename: payload.filename,
            destination: uploader.displayName,
            byteCount: payload.data.count)

        let task = Task { [weak self] in
            _ = await self?.perform(
                payload, to: uploader, options: options,
                historyID: historyID, notify: notify, activityID: id)
        }

        activity.register(task: task, for: id)
        activity.register(retry: { [weak self] in
            self?.send(payload, to: uploader, options: options, historyID: historyID, notify: notify)
        }, for: id)
    }

    /// Uploads and waits for the link.
    ///
    /// Shortcuts actions have to hand a URL back to the next step, so they need
    /// the result rather than a fire-and-forget task.  The first destination is
    /// awaited; any others still run in the background.
    func uploadAwaiting(
        _ payload: UploadPayload,
        options: Set<AfterCaptureOption>,
        historyID: UUID? = nil
    ) async -> UploadResult? {
        let built = destinations(for: options)
        for problem in built.problems { report(problem) }
        guard let first = built.uploaders.first else { return nil }

        for other in built.uploaders.dropFirst() {
            send(payload, to: other, options: options, historyID: historyID, notify: false)
        }

        let id = UploadActivityCenter.shared.begin(
            filename: payload.filename,
            destination: first.displayName,
            byteCount: payload.data.count)
        return await perform(
            payload, to: first, options: options,
            historyID: historyID, notify: false, activityID: id)
    }

    /// The upload itself, shared by the awaited and fire-and-forget paths.
    @discardableResult
    private func perform(
        _ payload: UploadPayload,
        to uploader: any Uploader,
        options: Set<AfterCaptureOption>,
        historyID: UUID?,
        notify: Bool,
        activityID id: UUID
    ) async -> UploadResult? {
        let activity = UploadActivityCenter.shared
        do {
            let result = try await uploader.upload(payload) { fraction in
                Task { @MainActor in activity.update(id: id, fraction: fraction) }
            }
            guard !Task.isCancelled else { return nil }
            activity.succeed(id: id, url: result.url, deletionURL: result.deletionURL)
            let link = await finish(result: result, options: options, historyID: historyID, notify: notify)
            return UploadResult(
                url: link,
                deletionURL: result.deletionURL,
                thumbnailURL: result.thumbnailURL,
                destination: result.destination)
        } catch is CancellationError {
            activity.cancel(id: id)
            return nil
        } catch {
            activity.fail(id: id, message: error.localizedDescription)
            await Self.postNotification(
                title: "Upload failed — \(uploader.displayName)",
                body: error.localizedDescription)
            return nil
        }
    }

    /// Uploads an image, encoding it as PNG first.
    ///
    /// Every capture comes through here, most of them with nothing to upload to,
    /// so the image is only encoded once there is a destination for it.
    func uploadImage(
        _ image: CGImage,
        filename: String = "screenshot.png",
        options: Set<AfterCaptureOption>,
        historyID: UUID? = nil,
        notifyOnSuccess: Bool = false
    ) {
        let uploaders = readyUploaders(for: options)
        guard !uploaders.isEmpty else { return }
        Task {
            guard let data = await ImageEncoding.pngDataInBackground(from: image) else {
                report("Could not encode the image for upload.")
                return
            }
            let payload = UploadPayload(
                data: data, filename: Self.pngFilename(filename), contentType: "image/png")
            for uploader in uploaders {
                send(payload, to: uploader, options: options, historyID: historyID, notify: notifyOnSuccess)
            }
        }
    }

    /// Uploads are always PNG, so a capture saved as JPEG must not lend its
    /// extension to one: hosts serve the file by its name.
    static func pngFilename(_ filename: String) -> String {
        (filename as NSString).deletingPathExtension + ".png"
    }

    // MARK: - Completion

    /// - Returns: the link that ended up on the clipboard — shortened when a
    ///   shortener is configured, so callers report the same URL the user has.
    @discardableResult
    private func finish(
        result: UploadResult,
        options: Set<AfterCaptureOption>,
        historyID: UUID?,
        notify: Bool
    ) async -> URL {
        var link = result.url
        if options.contains(.shortenURL) {
            do {
                link = try await shorten(link)
            } catch {
                // A failed shortener must not lose the working link.
                report("URL shortener failed: \(error.localizedDescription)")
            }
        }

        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(Self.format(link), forType: .string)

        if let historyID {
            CaptureHistoryManager.shared.attachUpload(
                id: historyID,
                url: link,
                deletionURL: result.deletionURL,
                destination: result.destination)
        }

        if options.contains(.openUploadedURL) { NSWorkspace.shared.open(link) }
        if notify { await Self.postNotification(title: "Upload complete", body: link.absoluteString) }
        return link
    }

    /// Runs `url` through the configured shortener; returns it unchanged when
    /// no shortener is selected.
    func shorten(_ url: URL) async throws -> URL {
        let service = ShortenerService(rawValue: Defaults[.urlShortenerService]) ?? .none
        guard let shortener = service.makeShortener(
            customURLTemplate: Defaults[.customShortenerURLTemplate],
            customResponseTemplate: Defaults[.customShortenerResponseTemplate])
        else { return url }
        return try await shortener.shorten(url)
    }

    /// Wraps the link in the format chosen in Settings → Pipeline.
    static func format(_ url: URL) -> String {
        let raw = url.absoluteString
        switch Defaults[.uploadLinkFormat] {
        case "html":     return "<img src=\"\(raw)\" alt=\"Screenshot\">"
        case "markdown": return "![Screenshot](\(raw))"
        case "bbcode":   return "[img]\(raw)[/img]"
        default:         return raw
        }
    }

    // MARK: - Manual entry points

    /// Options that describe uploading, with every capture-side task stripped —
    /// a manual upload must not re-print or re-pin anything.
    private var manualOptions: Set<AfterCaptureOption> {
        let uploadRelated: Set<AfterCaptureOption> = [
            .uploadToImgur, .uploadToS3, .uploadCustomHTTP, .uploadToSFTP,
            .shortenURL, .openUploadedURL,
        ]
        var options = Set(Defaults[.afterCaptureOptions]).intersection(uploadRelated)
        // Nothing enabled yet: fall back to the one destination that is ready.
        if destinations(for: options).isEmpty {
            for candidate in [AfterCaptureOption.uploadCustomHTTP, .uploadToS3, .uploadToSFTP, .uploadToImgur]
            where !destinations(for: [candidate]).isEmpty {
                options.insert(candidate)
                break
            }
        }
        return options
    }

    /// The first upload destination whose settings are complete, for callers
    /// that were told to upload but not where to.
    func firstReadyUploadDestination() -> AfterCaptureOption? {
        let configured = Set(Defaults[.afterCaptureOptions])
        let order: [AfterCaptureOption] = [
            .uploadCustomHTTP, .uploadToS3, .uploadToSFTP, .uploadToImgur,
        ]
        // Prefer one the user already turned on.
        if let enabled = order.first(where: { configured.contains($0) && !destinations(for: [$0]).isEmpty }) {
            return enabled
        }
        return order.first { !destinations(for: [$0]).isEmpty }
    }

    /// Uploads a file from disk.
    func uploadFile(at url: URL) {
        do {
            let data = try Data(contentsOf: url)
            manualUpload(
                UploadPayload(
                    data: data,
                    filename: url.lastPathComponent,
                    contentType: ImageEncoding.mimeType(forPathExtension: url.pathExtension)),
                localPath: url.path)
        } catch {
            report("Could not read \(url.lastPathComponent): \(error.localizedDescription)",
                   filename: url.lastPathComponent)
        }
    }

    /// Uploads an image that came from somewhere other than a capture — the
    /// clipboard, or a drag out of another app.
    func uploadImage(_ image: CGImage, named filename: String = "image.png") {
        Task {
            guard let data = await ImageEncoding.pngDataInBackground(from: image) else {
                report("Could not encode the image for upload.")
                return
            }
            manualUpload(UploadPayload(data: data, filename: filename, contentType: "image/png"), localPath: nil)
        }
    }

    /// Uploads plain text as a file — ShareX's text uploader, in miniature.
    func uploadText(_ text: String, named filename: String = "clipboard.txt") {
        manualUpload(
            UploadPayload(data: Data(text.utf8), filename: filename, contentType: "text/plain"),
            localPath: nil)
    }

    /// Opens a file picker and uploads the chosen file.
    func promptForFileUpload() {
        let panel = NSOpenPanel()
        panel.title = "Upload File"
        panel.canChooseFiles = true
        panel.canChooseDirectories = false
        panel.allowsMultipleSelection = true
        NSApp.activate(ignoringOtherApps: true)
        guard panel.runModal() == .OK else { return }
        for url in panel.urls { uploadFile(at: url) }
    }

    /// Uploads whatever the clipboard holds — a file, an image, or text.
    func uploadClipboard() {
        let pasteboard = NSPasteboard.general

        if let url = (pasteboard.readObjects(forClasses: [NSURL.self]) as? [URL])?
            .first(where: { $0.isFileURL }) {
            uploadFile(at: url)
            return
        }

        if let image = pasteboard.readObjects(forClasses: [NSImage.self])?.first as? NSImage,
           let cgImage = image.cgImage(forProposedRect: nil, context: nil, hints: nil) {
            uploadImage(cgImage, named: "clipboard.png")
            return
        }

        if let text = pasteboard.string(forType: .string), !text.isEmpty {
            uploadText(text)
            return
        }

        report("The clipboard holds nothing that can be uploaded.")
    }

    /// Shared tail for every manual upload: check a destination exists, record
    /// the entry so the link is recoverable later, then send it.
    private func manualUpload(_ payload: UploadPayload, localPath: String?) {
        let options = manualOptions
        guard !destinations(for: options).isEmpty else {
            report("No upload destination is configured. Set one up in Settings → Pipeline.",
                   filename: payload.filename)
            return
        }
        let historyID = recordManualUpload(payload: payload, localPath: localPath)
        upload(payload, options: options, historyID: historyID, notifyOnSuccess: true)
    }

    // MARK: - History

    private func recordManualUpload(payload: UploadPayload, localPath: String?) -> UUID {
        var thumbnail: Data?
        var pixelSize = (width: 0, height: 0)
        if payload.isImage,
           let source = NSImage(data: payload.data)?
               .cgImage(forProposedRect: nil, context: nil, hints: nil) {
            thumbnail = CaptureHistoryManager.makeThumbnail(from: source)
            pixelSize = (source.width, source.height)
        }
        let item = HistoryItem(
            filePath: localPath,
            sourceRect: .zero,
            scaleFactor: 1,
            widthPx: pixelSize.width,
            heightPx: pixelSize.height,
            thumbnailData: thumbnail,
            title: payload.filename)
        CaptureHistoryManager.shared.add(item)
        return item.id
    }

    // MARK: - Feedback

    static func postNotification(title: String, body: String) async {
        let center = UNUserNotificationCenter.current()
        _ = try? await center.requestAuthorization(options: [.alert, .sound])
        let content = UNMutableNotificationContent()
        content.title = title
        content.body  = body
        try? await center.add(
            UNNotificationRequest(identifier: UUID().uuidString, content: content, trigger: nil))
    }

    /// Reports a problem without stealing focus: a row in the Uploads panel and
    /// a notification, instead of the modal alert this used to throw up.
    private func report(_ message: String, destination: String = "Reticle", filename: String = "") {
        UploadActivityCenter.shared.reportProblem(message, destination: destination, filename: filename)
        Task { await Self.postNotification(title: "Upload failed", body: message) }
    }
}
