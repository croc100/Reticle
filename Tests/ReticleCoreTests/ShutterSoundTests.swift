@testable import ReticleCore
import XCTest

final class ShutterSoundTests: XCTestCase {

    /// Every sound offered in Settings has to exist, or the shutter is silent.
    func testOfferedSoundsExist() {
        for name in ["", "Grab", "Glass", "Blow", "Funk", "Pop", "Tink"] {
            XCTAssertNotNil(ShutterSound.url(named: name), "missing: \(name)")
        }
    }

    func testUnknownSoundIsNil() {
        XCTAssertNil(ShutterSound.url(named: "No Such Sound"))
    }
}
