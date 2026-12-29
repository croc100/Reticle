import AppKit
import CoreImage
import CoreImage.CIFilterBuiltins
import Foundation
import Vision

/// Generates and reads QR codes — ShareX's QR tool, on Vision and Core Image.
public enum QRCodeTool {

    // MARK: - Decoding

    /// A barcode found in an image.
    public struct Barcode: Sendable, Identifiable {
        public let id = UUID()
        /// Decoded payload, e.g. a URL or plain text.
        public let payload: String
        /// Symbology name as Vision reports it, e.g. "QR", "EAN13".
        public let symbology: String
    }

    /// Finds every QR code and barcode in `image`.
    public static func decode(_ image: CGImage) async throws -> [Barcode] {
        try await withCheckedThrowingContinuation { continuation in
            let request = VNDetectBarcodesRequest { request, error in
                if let error {
                    continuation.resume(throwing: error)
                    return
                }
                let observations = request.results as? [VNBarcodeObservation] ?? []
                let codes: [Barcode] = observations.compactMap { observation in
                    guard let payload = observation.payloadStringValue else { return nil }
                    let name = observation.symbology.rawValue
                        .replacingOccurrences(of: "VNBarcodeSymbology", with: "")
                    return Barcode(payload: payload, symbology: name)
                }
                continuation.resume(returning: codes)
            }
            do {
                try VNImageRequestHandler(cgImage: image, options: [:]).perform([request])
            } catch {
                continuation.resume(throwing: error)
            }
        }
    }

    // MARK: - Encoding

    public enum QRError: LocalizedError {
        case encodingFailed

        public var errorDescription: String? {
            switch self {
            case .encodingFailed: return "Could not generate a QR code for that text."
            }
        }
    }

    /// Renders `text` as a QR code `side` points wide.
    ///
    /// Core Image emits a tiny bitmap — one pixel per module — so it is scaled
    /// up with nearest-neighbour sampling to keep the edges crisp.
    public static func generate(
        text: String,
        side: CGFloat = 512,
        correctionLevel: String = "M"
    ) throws -> CGImage {
        let filter = CIFilter.qrCodeGenerator()
        filter.message = Data(text.utf8)
        filter.correctionLevel = correctionLevel

        guard let output = filter.outputImage else { throw QRError.encodingFailed }

        let scale = max(side / output.extent.width, 1)
        let scaled = output.transformed(by: CGAffineTransform(scaleX: scale, y: scale))

        let context = CIContext(options: [.useSoftwareRenderer: false])
        guard let cgImage = context.createCGImage(scaled, from: scaled.extent) else {
            throw QRError.encodingFailed
        }
        return cgImage
    }
}

// MARK: - Encoding to file data

public extension QRCodeTool {
    /// PNG bytes for a generated code, for "Save…" and clipboard use.
    static func pngData(from image: CGImage) -> Data? {
        let nsImage = NSBitmapImageRep(cgImage: image)
        return nsImage.representation(using: .png, properties: [:])
    }
}
