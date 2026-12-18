import XCTest

@testable import ReticleCore

/// ⌘C and ⌘S work by overriding the capture's destinations, so the mapping from
/// intent to destination names is the whole feature.
final class CaptureIntentTests: XCTestCase {

    func testPipelineLeavesDestinationsAlone() {
        XCTAssertNil(CaptureIntent.pipeline.forcedDestinations)
    }

    func testCopyOnlyForcesTheClipboard() {
        XCTAssertEqual(CaptureIntent.copyOnly.forcedDestinations, ["clipboard"])
    }

    func testSaveOnlyForcesTheLocalFile() {
        XCTAssertEqual(CaptureIntent.saveOnly.forcedDestinations, ["localFile"])
    }

    /// The names have to match the strings `CaptureCoordinator` switches on for
    /// workflow profiles; a typo here silently drops the output.
    func testForcedNamesMatchWorkflowDestinationNames() {
        let known = ["clipboard", "localFile", "imgur", "s3", "sftp", "customHTTP"]
        for intent in [CaptureIntent.copyOnly, .saveOnly] {
            for name in intent.forcedDestinations ?? [] {
                XCTAssertTrue(known.contains(name), "'\(name)' is not a destination the coordinator knows")
            }
        }
    }
}
