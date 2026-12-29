import AppIntents
import CoreGraphics
import Foundation
import ReticleUploaders
import UniformTypeIdentifiers

// MARK: - Area

/// The capture a Shortcut asks for.
enum CaptureAreaAppEnum: String, AppEnum {
    case region
    case window
    case fullScreen
    case lastRegion

    static var typeDisplayRepresentation: TypeDisplayRepresentation { "Capture Area" }

    static var caseDisplayRepresentations: [CaptureAreaAppEnum: DisplayRepresentation] = [
        .region:     DisplayRepresentation(title: "Region", subtitle: "Pick an area on screen"),
        .window:     DisplayRepresentation(title: "Window", subtitle: "Click a window to capture it"),
        .fullScreen: DisplayRepresentation(title: "Full Screen", subtitle: "The screen the pointer is on"),
        .lastRegion: DisplayRepresentation(title: "Last Region", subtitle: "Repeat the previous area"),
    ]

    var coordinatorArea: CaptureCoordinator.IntentCaptureArea {
        switch self {
        case .region:     return .region
        case .window:     return .window
        case .fullScreen: return .fullScreen
        case .lastRegion: return .lastRegion
        }
    }
}

// MARK: - Capture

/// "Capture Screenshot" — returns the image so the next Shortcuts step can use it.
struct CaptureScreenshotIntent: AppIntent {
    static var title: LocalizedStringResource = "Capture Screenshot"
    static var description = IntentDescription(
        "Takes a screenshot with Reticle and returns the image.",
        categoryName: "Capture")

    /// The overlay is the app's own UI; it brings itself forward.
    static var openAppWhenRun: Bool = false

    @Parameter(title: "Area", default: .region)
    var area: CaptureAreaAppEnum

    @Parameter(title: "Save to File", default: true)
    var saveToFile: Bool

    static var parameterSummary: some ParameterSummary {
        Summary("Capture \(\.$area)") {
            \.$saveToFile
        }
    }

    @MainActor
    func perform() async throws -> some IntentResult & ReturnsValue<IntentFile> {
        guard let outcome = await CaptureCoordinator.shared.capture(
            area: area.coordinatorArea, saveToFile: saveToFile)
        else {
            throw ReticleIntentError.captureCancelled
        }
        return .result(value: try outcome.intentFile())
    }
}

// MARK: - Capture and upload

/// "Capture and Upload" — the automation-shaped action: returns the link.
struct CaptureAndUploadIntent: AppIntent {
    static var title: LocalizedStringResource = "Capture and Upload"
    static var description = IntentDescription(
        "Takes a screenshot, uploads it to your configured destination, and returns the link.",
        categoryName: "Capture")

    static var openAppWhenRun: Bool = false

    @Parameter(title: "Area", default: .region)
    var area: CaptureAreaAppEnum

    static var parameterSummary: some ParameterSummary {
        Summary("Capture \(\.$area) and upload")
    }

    @MainActor
    func perform() async throws -> some IntentResult & ReturnsValue<URL> {
        guard let outcome = await CaptureCoordinator.shared.capture(
            area: area.coordinatorArea, saveToFile: true, upload: true)
        else {
            throw ReticleIntentError.captureCancelled
        }
        guard let link = outcome.uploadedURL else {
            throw ReticleIntentError.noUploadDestination
        }
        return .result(value: link)
    }
}

// MARK: - Scan codes

/// "Scan QR Code" — pick a region, get the payload as text.
struct ScanQRCodeIntent: AppIntent {
    static var title: LocalizedStringResource = "Scan QR Code"
    static var description = IntentDescription(
        "Select an area of the screen and return the text of any QR code or barcode in it.",
        categoryName: "Utilities")

    static var openAppWhenRun: Bool = false

    @MainActor
    func perform() async throws -> some IntentResult & ReturnsValue<[String]> {
        let codes = try await CaptureCoordinator.shared.scanCodes()
        guard !codes.isEmpty else { throw ReticleIntentError.noCodeFound }
        return .result(value: codes.map(\.payload))
    }
}

// MARK: - Shared helpers

extension CaptureOutcome {
    /// The capture as a file Shortcuts can pass along.
    func intentFile() throws -> IntentFile {
        if let fileURL {
            return IntentFile(fileURL: fileURL, filename: fileURL.lastPathComponent,
                              type: UTType(filenameExtension: fileURL.pathExtension) ?? .image)
        }
        guard let data = ImageEncoding.pngData(from: image) else {
            throw ReticleIntentError.encodingFailed
        }
        return IntentFile(data: data, filename: "screenshot.png", type: .png)
    }
}

// MARK: - Errors

enum ReticleIntentError: Error, CustomLocalizedStringResourceConvertible {
    case captureCancelled
    case noUploadDestination
    case noCodeFound
    case encodingFailed
    case fileUnreadable(String)
    case recordingNotRunning
    case recordingProducedNoFile

    var localizedStringResource: LocalizedStringResource {
        switch self {
        case .captureCancelled:
            return "The capture was cancelled."
        case .noUploadDestination:
            return "No upload destination is configured. Set one up in Reticle → Settings → Pipeline."
        case .noCodeFound:
            return "No QR code or barcode was found in that area."
        case .encodingFailed:
            return "The capture could not be encoded as PNG."
        case .fileUnreadable(let name):
            return "Could not read \(name)."
        case .recordingNotRunning:
            return "Reticle is not recording."
        case .recordingProducedNoFile:
            return "The recording did not produce a file."
        }
    }
}
