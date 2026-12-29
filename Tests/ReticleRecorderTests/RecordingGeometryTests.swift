import CoreGraphics
import XCTest
@testable import ReticleRecorder

final class RecordingGeometryTests: XCTestCase {

    private let display = CGRect(x: 0, y: 0, width: 1512, height: 982)

    func testFullDisplayUsesBackingPixels() throws {
        let geometry = try XCTUnwrap(RecordingGeometry(
            captureRect: nil, displayFrame: display, scale: 2, limits: .mp4))
        XCTAssertNil(geometry.sourceRect)
        XCTAssertEqual(geometry.width, 3024)
        XCTAssertEqual(geometry.height, 1964)
    }

    /// AppKit's y grows upward, ScreenCaptureKit's downward.
    func testRegionIsFlippedToTopLeftOrigin() throws {
        let geometry = try XCTUnwrap(RecordingGeometry(
            captureRect: CGRect(x: 100, y: 82, width: 400, height: 300),
            displayFrame: display, scale: 2, limits: .mp4))
        XCTAssertEqual(geometry.sourceRect, CGRect(x: 100, y: 600, width: 400, height: 300))
        XCTAssertEqual(geometry.width, 800)
        XCTAssertEqual(geometry.height, 600)
    }

    func testRegionOnADisplayWithNegativeOrigin() throws {
        let geometry = try XCTUnwrap(RecordingGeometry(
            captureRect: CGRect(x: -1900, y: -480, width: 200, height: 100),
            displayFrame: CGRect(x: -1920, y: -500, width: 1920, height: 1080),
            scale: 1, limits: .mp4))
        XCTAssertEqual(geometry.sourceRect, CGRect(x: 20, y: 960, width: 200, height: 100))
    }

    func testRegionIsClippedToTheDisplay() throws {
        let geometry = try XCTUnwrap(RecordingGeometry(
            captureRect: CGRect(x: 1412, y: 0, width: 500, height: 100),
            displayFrame: display, scale: 1, limits: .mp4))
        XCTAssertEqual(geometry.sourceRect?.width, 100)
        XCTAssertNil(RecordingGeometry(
            captureRect: CGRect(x: 5000, y: 0, width: 500, height: 100),
            displayFrame: display, scale: 1, limits: .mp4))
    }

    func testOversizedDisplaysAreScaledToTheFormat() throws {
        let sixK = CGRect(x: 0, y: 0, width: 3008, height: 1692)
        let mp4 = try XCTUnwrap(RecordingGeometry(
            captureRect: nil, displayFrame: sixK, scale: 2, limits: .mp4))
        XCTAssertLessThanOrEqual(mp4.width, 4096)
        XCTAssertLessThanOrEqual(mp4.width * mp4.height, 4096 * 2304)
        XCTAssertEqual(Double(mp4.width) / Double(mp4.height), 3008.0 / 1692.0, accuracy: 0.01)

        let gif = try XCTUnwrap(RecordingGeometry(
            captureRect: nil, displayFrame: sixK, scale: 2, limits: .gif))
        XCTAssertEqual(gif.width, 1280)
    }

    func testDimensionsAreEvenAndTinyAreasAreRefused() throws {
        let odd = try XCTUnwrap(RecordingGeometry(
            captureRect: CGRect(x: 0, y: 0, width: 101, height: 51),
            displayFrame: display, scale: 1, limits: .mp4))
        XCTAssertEqual(odd.width, 100)
        XCTAssertEqual(odd.height, 50)
        XCTAssertNil(RecordingGeometry(
            captureRect: CGRect(x: 0, y: 0, width: 1, height: 1),
            displayFrame: display, scale: 1, limits: .mp4))
    }

    func testAFinishedRecordingDoesNotBlockTheNext() {
        XCTAssertTrue(RecordingState.idle.canStart)
        XCTAssertTrue(RecordingState.done(URL(fileURLWithPath: "/tmp/a.mp4")).canStart)
        XCTAssertTrue(RecordingState.failed(RecordingError.noDisplay).canStart)
        XCTAssertFalse(RecordingState.recording.canStart)
        XCTAssertFalse(RecordingState.encoding.canStart)
    }
}
