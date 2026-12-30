import Vision
import CoreGraphics
import ReticleCore

public struct OCRProcessor {
    /// BCP-47 language codes to hint to Vision; empty = auto-detect.
    public var languages: [String] = []

    public init(languages: [String] = []) {
        self.languages = languages
    }

    /// All languages Vision supports on this system for text recognition.
    public static var supportedLanguages: [String] {
        (try? VNRecognizeTextRequest.supportedRecognitionLanguages(for: .accurate, revision: VNRecognizeTextRequestRevision3)) ?? []
    }

    public func recognizeText(in image: CGImage) async throws -> String {
        let languages = languages
        return try await VisionRunner.run {
            let request = VNRecognizeTextRequest()
            request.recognitionLevel = .accurate
            request.usesLanguageCorrection = true
            if !languages.isEmpty {
                request.recognitionLanguages = languages
            }
            try VNImageRequestHandler(cgImage: image, options: [:]).perform([request])
            return (request.results ?? [])
                .compactMap { $0.topCandidates(1).first?.string }
                .joined(separator: "\n")
        }
    }
}
