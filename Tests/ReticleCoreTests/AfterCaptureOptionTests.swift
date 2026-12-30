import XCTest

@testable import ReticleCore

/// Destination names are strings shared by three places — workflow profiles,
/// the capture coordinator's switch, and the Shortcuts actions. A mismatch
/// silently drops the output instead of failing, so pin them down here.
final class AfterCaptureOptionTests: XCTestCase {

    /// The exact set `CaptureCoordinator` maps back to options.
    private let coordinatorNames = ["clipboard", "localFile", "imgur", "s3", "sftp", "customHTTP"]

    func testEveryOutputOptionHasADestinationName() {
        let outputs: [AfterCaptureOption] = [
            .copyToClipboard, .saveToFile, .uploadToImgur,
            .uploadToS3, .uploadToSFTP, .uploadCustomHTTP,
        ]
        for option in outputs {
            XCTAssertNotNil(option.workflowDestinationName, "\(option.rawValue) has no destination name")
        }
    }

    func testDestinationNamesAreTheOnesTheCoordinatorKnows() {
        let names = AfterCaptureOption.allCases.compactMap(\.workflowDestinationName)
        XCTAssertEqual(Set(names), Set(coordinatorNames))
    }

    func testNamesAreUnique() {
        let names = AfterCaptureOption.allCases.compactMap(\.workflowDestinationName)
        XCTAssertEqual(names.count, Set(names).count)
    }

    func testNonOutputTasksHaveNoDestinationName() {
        for option in [AfterCaptureOption.ocr, .scanQRCode, .watermark, .print, .shortenURL, .pinToScreen] {
            XCTAssertNil(option.workflowDestinationName, "\(option.rawValue) should not be a destination")
        }
    }

    /// Image transforms run before output; mislabelling one would upload the
    /// unredacted original, which is the failure redaction exists to prevent.
    func testRedactionAndStampsAreImageTransforms() {
        XCTAssertTrue(AfterCaptureOption.autoRedactPII.isImageTransform)
        XCTAssertTrue(AfterCaptureOption.watermark.isImageTransform)
        XCTAssertTrue(AfterCaptureOption.imageBorder.isImageTransform)
        XCTAssertTrue(AfterCaptureOption.beautify.isImageTransform)
        XCTAssertFalse(AfterCaptureOption.saveToFile.isImageTransform)
        XCTAssertFalse(AfterCaptureOption.uploadToImgur.isImageTransform)
    }
}
