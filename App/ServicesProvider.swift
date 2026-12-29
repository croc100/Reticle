import AppKit
import Defaults
import ReticleVision

/// Reticle's entries in the system **Services** menu.
///
/// Services are the macOS answer to "I already have this thing selected
/// somewhere else" — a file in Finder, an image in Preview, a URL in a browser.
/// Right-click → Services → Upload with Reticle, with no window and no drag.
@MainActor
final class ServicesProvider: NSObject {

    static let shared = ServicesProvider()
    private override init() { super.init() }

    /// Registers the provider and asks the system to re-read `NSServices`.
    static func register() {
        NSApp.servicesProvider = shared
        // Without this the menu only updates after the app has been seen by pbs,
        // which can be a login away on a freshly installed build.
        NSUpdateDynamicServices()
    }

    // MARK: - Upload

    @objc
    func uploadWithReticle(
        _ pasteboard: NSPasteboard,
        userData: String?,
        error: AutoreleasingUnsafeMutablePointer<NSString>
    ) {
        let payloads = Self.readPayloads(from: pasteboard)
        guard !payloads.isEmpty else {
            error.pointee = "Reticle could not read anything uploadable from the selection." as NSString
            return
        }
        for payload in payloads {
            switch payload {
            case .file(let url):   UploadService.shared.uploadFile(at: url)
            case .image(let image): UploadService.shared.uploadImage(image, named: "image.png")
            case .text(let text):  UploadService.shared.uploadText(text)
            }
        }
    }

    // MARK: - Pin to screen

    @objc
    func pinWithReticle(
        _ pasteboard: NSPasteboard,
        userData: String?,
        error: AutoreleasingUnsafeMutablePointer<NSString>
    ) {
        guard let image = Self.readImage(from: pasteboard) else {
            error.pointee = "Reticle could not read an image from the selection." as NSString
            return
        }
        PinToScreenPanel.pin(image: image)
    }

    // MARK: - OCR

    @objc
    func extractTextWithReticle(
        _ pasteboard: NSPasteboard,
        userData: String?,
        error: AutoreleasingUnsafeMutablePointer<NSString>
    ) {
        guard let image = Self.readImage(from: pasteboard) else {
            error.pointee = "Reticle could not read an image from the selection." as NSString
            return
        }
        Task {
            do {
                let text = try await OCRProcessor(languages: Defaults[.ocrLanguages])
                    .recognizeText(in: image)
                OCRResultPanel.shared.show(text: text)
            } catch {
                OCRResultPanel.shared.show(text: "OCR failed: \(error.localizedDescription)")
            }
        }
    }

    // MARK: - Pasteboard reading

    private enum ServicePayload {
        case file(URL)
        case image(CGImage)
        case text(String)
    }

    /// Files first: a selected file keeps its name and type, which an image
    /// rendered onto the pasteboard would lose.
    private static func readPayloads(from pasteboard: NSPasteboard) -> [ServicePayload] {
        if let urls = pasteboard.readObjects(forClasses: [NSURL.self]) as? [URL] {
            let files = urls.filter(\.isFileURL)
            if !files.isEmpty { return files.map { .file($0) } }
        }
        if let image = readImage(from: pasteboard) {
            return [.image(image)]
        }
        if let text = pasteboard.string(forType: .string), !text.isEmpty {
            return [.text(text)]
        }
        return []
    }

    private static func readImage(from pasteboard: NSPasteboard) -> CGImage? {
        if let image = pasteboard.readObjects(forClasses: [NSImage.self])?.first as? NSImage {
            return image.cgImage(forProposedRect: nil, context: nil, hints: nil)
        }
        // A selected image file arrives as a URL, not as image data.
        if let url = (pasteboard.readObjects(forClasses: [NSURL.self]) as? [URL])?
            .first(where: \.isFileURL),
           let image = NSImage(contentsOf: url) {
            return image.cgImage(forProposedRect: nil, context: nil, hints: nil)
        }
        return nil
    }
}
