@testable import ReticleUploaders
import XCTest

final class UploadCancellationTests: XCTestCase {

    func testCancelledRequestStaysACancellation() {
        XCTAssertTrue(UploadError.from(URLError(.cancelled)) is CancellationError)
        XCTAssertTrue(UploadError.from(CancellationError()) is CancellationError)
    }

    func testOtherFailuresAreNetworkErrors() {
        guard case UploadError.networkError = UploadError.from(URLError(.timedOut)) else {
            return XCTFail("expected a network error")
        }
    }
}
