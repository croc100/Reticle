import Foundation
import XCTest

@testable import ReticleCore

/// History is persisted as JSON and read back by later versions of the app, so
/// every field added here has to decode from a file written before it existed.
final class HistoryItemTests: XCTestCase {

    func testDecodesHistoryWrittenBeforeUploadAndSearchFieldsExisted() throws {
        let legacy = """
        [{
          "id": "7E3C4A26-5F0E-4E64-9E2E-9F2A2B9C1D11",
          "capturedAt": 760000000,
          "sourceRect": { "x": 0, "y": 0, "width": 100, "height": 80 },
          "scaleFactor": 2,
          "widthPx": 200,
          "heightPx": 160,
          "title": ""
        }]
        """
        let items = try JSONDecoder().decode([HistoryItem].self, from: Data(legacy.utf8))

        XCTAssertEqual(items.count, 1)
        XCTAssertEqual(items[0].widthPx, 200)
        XCTAssertNil(items[0].uploadURL)
        XCTAssertNil(items[0].deletionURL)
        XCTAssertNil(items[0].destination)
        XCTAssertNil(items[0].searchText)
    }

    func testRoundTripsEveryField() throws {
        let item = HistoryItem(
            filePath: "/tmp/shot.png",
            sourceRect: CGRect(x: 1, y: 2, width: 3, height: 4),
            scaleFactor: 2,
            widthPx: 10,
            heightPx: 20,
            thumbnailData: Data([0x01, 0x02]),
            title: "A capture",
            uploadURL: "https://example.com/a.png",
            deletionURL: "https://example.com/delete/a",
            destination: "Imgur",
            searchText: "error: something went wrong")

        let data = try JSONEncoder().encode(item)
        let decoded = try JSONDecoder().decode(HistoryItem.self, from: data)

        XCTAssertEqual(decoded.id, item.id)
        XCTAssertEqual(decoded.filePath, item.filePath)
        XCTAssertEqual(decoded.fileURL?.path, "/tmp/shot.png")
        XCTAssertEqual(decoded.uploadURL, item.uploadURL)
        XCTAssertEqual(decoded.deletionURL, item.deletionURL)
        XCTAssertEqual(decoded.destination, item.destination)
        XCTAssertEqual(decoded.searchText, item.searchText)
        XCTAssertEqual(decoded.sourceRect.cgRect, item.sourceRect.cgRect)
        XCTAssertEqual(decoded.thumbnailData, item.thumbnailData)
    }
}
