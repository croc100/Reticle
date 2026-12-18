import AppIntents
import Foundation
import ReticleCore
import ReticleUploaders
import UniformTypeIdentifiers

// MARK: - Upload a file

/// "Upload File" — the action that makes Reticle useful to other Shortcuts:
/// anything that produces a file can hand it over and get a link back.
struct UploadFileIntent: AppIntent {
    static var title: LocalizedStringResource = "Upload File"
    static var description = IntentDescription(
        "Uploads a file to your configured Reticle destination and returns the link.",
        categoryName: "Upload")

    static var openAppWhenRun: Bool = false

    @Parameter(title: "File", supportedTypeIdentifiers: ["public.item"])
    var file: IntentFile

    static var parameterSummary: some ParameterSummary {
        Summary("Upload \(\.$file)")
    }

    @MainActor
    func perform() async throws -> some IntentResult & ReturnsValue<URL> {
        let data: Data
        if let url = file.fileURL {
            guard let contents = try? Data(contentsOf: url) else {
                throw ReticleIntentError.fileUnreadable(file.filename)
            }
            data = contents
        } else {
            data = file.data
        }

        let payload = UploadPayload(
            data: data,
            filename: file.filename,
            contentType: file.type?.preferredMIMEType
                ?? ImageEncoding.mimeType(forPathExtension: (file.filename as NSString).pathExtension))

        guard let option = UploadService.shared.firstReadyUploadDestination() else {
            throw ReticleIntentError.noUploadDestination
        }
        guard let result = await UploadService.shared.uploadAwaiting(payload, options: [option]) else {
            throw ReticleIntentError.noUploadDestination
        }
        return .result(value: result.url)
    }
}

// MARK: - Last link

/// "Get Last Upload Link" — for Shortcuts that run after a manual capture.
struct LastUploadLinkIntent: AppIntent {
    static var title: LocalizedStringResource = "Get Last Upload Link"
    static var description = IntentDescription(
        "Returns the link of the most recent successful upload.",
        categoryName: "Upload")

    static var openAppWhenRun: Bool = false

    @MainActor
    func perform() async throws -> some IntentResult & ReturnsValue<URL?> {
        .result(value: UploadActivityCenter.shared.latestLink)
    }
}

// MARK: - Recording

struct StartRecordingIntent: AppIntent {
    static var title: LocalizedStringResource = "Start Screen Recording"
    static var description = IntentDescription(
        "Starts a Reticle screen recording. Pick the area on screen when it begins.",
        categoryName: "Recording")

    static var openAppWhenRun: Bool = false

    @MainActor
    func perform() async throws -> some IntentResult {
        ScreenRecorderController.shared.startInteractive()
        return .result()
    }
}

struct StopRecordingIntent: AppIntent {
    static var title: LocalizedStringResource = "Stop Screen Recording"
    static var description = IntentDescription(
        "Stops the current Reticle recording and returns the video file.",
        categoryName: "Recording")

    static var openAppWhenRun: Bool = false

    @MainActor
    func perform() async throws -> some IntentResult & ReturnsValue<IntentFile> {
        let recorder = ScreenRecorderController.shared
        guard recorder.isRecording else { throw ReticleIntentError.recordingNotRunning }
        recorder.stop()

        // Encoding finishes asynchronously; wait for the file rather than
        // handing Shortcuts an empty result.
        for _ in 0..<60 {
            if let url = recorder.lastOutputURL, !recorder.isRecording {
                return .result(value: IntentFile(
                    fileURL: url,
                    filename: url.lastPathComponent,
                    type: UTType(filenameExtension: url.pathExtension) ?? .movie))
            }
            try await Task.sleep(nanoseconds: 500_000_000)
        }
        throw ReticleIntentError.recordingProducedNoFile
    }
}
