import XCTest
@testable import ReticleCapture

final class PickableWindowsTests: XCTestCase {
    private func window(_ id: CGWindowID, layer: Int = 0, owner: String? = "com.example.app") -> PickableWindows.Candidate {
        .init(id: id, layer: layer, bundleID: owner)
    }

    func testRunsFromFrontToBack() {
        XCTAssertEqual(PickableWindows.order([window(1), window(2), window(3)], frontToBack: [3, 1, 2]), [3, 1, 2])
    }

    func testLeavesOutTheSystemsOwnWindows() {
        let candidates = [
            window(1, layer: 20, owner: "com.apple.dock"),
            window(2, layer: -2_147_483_624),
            window(3, owner: nil),
            window(4, owner: ""),
            window(5),
            window(6, layer: 101),
        ]
        XCTAssertEqual(PickableWindows.order(candidates, frontToBack: [1, 6, 5, 4, 3, 2]), [6, 5])
    }

    func testLeavesOutWindowsThatAreNotOnScreen() {
        XCTAssertEqual(PickableWindows.order([window(1), window(2)], frontToBack: [2]), [2])
    }
}
