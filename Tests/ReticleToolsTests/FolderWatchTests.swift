@testable import ReticleTools
import XCTest

final class FolderWatchTests: XCTestCase {

    private func stamp(_ size: Int) -> FolderSettler.Stamp {
        FolderSettler.Stamp(size: size, modified: Date(timeIntervalSince1970: 0))
    }

    func testExistingFilesAreIgnored() {
        var settler = FolderSettler(existing: ["old.png"])
        XCTAssertEqual(settler.scan(["old.png": stamp(1)]), [])
        XCTAssertFalse(settler.isWaiting)
    }

    func testFileIsReportedOnceItStopsGrowing() {
        var settler = FolderSettler(existing: [])
        XCTAssertEqual(settler.scan(["a.png": stamp(0)]), [])
        XCTAssertEqual(settler.scan(["a.png": stamp(0)]), [], "an empty file is not finished")
        XCTAssertEqual(settler.scan(["a.png": stamp(5)]), [])
        XCTAssertEqual(settler.scan(["a.png": stamp(9)]), [])
        XCTAssertTrue(settler.isWaiting)
        XCTAssertEqual(settler.scan(["a.png": stamp(9)]), ["a.png"])
        XCTAssertEqual(settler.scan(["a.png": stamp(9)]), [], "only once")
        XCTAssertFalse(settler.isWaiting)
    }

    func testFileThatComesBackIsNew() {
        var settler = FolderSettler(existing: ["a.png"])
        XCTAssertEqual(settler.scan([:]), [])
        XCTAssertEqual(settler.scan(["a.png": stamp(3)]), [])
        XCTAssertEqual(settler.scan(["a.png": stamp(3)]), ["a.png"])
    }

    func testFilter() {
        let images = FolderFilter("*.png, JPG;.gif")
        XCTAssertTrue(images.accepts("a.PNG"))
        XCTAssertTrue(images.accepts("b.jpg"))
        XCTAssertTrue(images.accepts("c.gif"))
        XCTAssertFalse(images.accepts("d.txt"))
        let all = FolderFilter()
        XCTAssertTrue(all.accepts("d.txt"))
        XCTAssertFalse(all.accepts("movie.mp4.crdownload"))
        XCTAssertFalse(all.accepts(".DS_Store"))
    }

    @MainActor
    func testWatcherReportsANewFile() async throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        try Data([1]).write(to: folder.appendingPathComponent("old.txt"))

        let found = expectation(description: "new file")
        var names: [String] = []
        let watcher = FolderWatcher(url: folder, filter: FolderFilter()) { url in
            names.append(url.lastPathComponent)
            found.fulfill()
        }
        watcher.start()
        defer { watcher.stop() }
        try Data([1, 2]).write(to: folder.appendingPathComponent("new.txt"))
        await fulfillment(of: [found], timeout: 20)
        XCTAssertEqual(names, ["new.txt"])
    }
}
