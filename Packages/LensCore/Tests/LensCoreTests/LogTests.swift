import XCTest
import CoreGraphics
@testable import LensCore

final class LogTests: XCTestCase {
    private func folder() -> URL { FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString) }

    func testLogKeepsNewestFirstAndClears() throws {
        let directory = folder()
        let log = LensLog(directory: directory)
        log.add(itemID: "glass-jar", stream: .recycling, cutout: nil, date: Date(timeIntervalSince1970: 1))
        log.add(itemID: "ceramic-mug", stream: nil, cutout: nil, date: Date(timeIntervalSince1970: 2))
        XCTAssertEqual(log.entries.map(\.itemID), ["ceramic-mug", "glass-jar"])
        XCTAssertEqual(LensLog(directory: directory).entries.count, 2)
        XCTAssertNil(LensLog(directory: directory).entries.first?.stream)
        log.clear()
        XCTAssertTrue(LensLog(directory: directory).entries.isEmpty)
    }

    func testLogSavesASmallThumbnailAndRemovesItOnClear() throws {
        let directory = folder()
        let log = LensLog(directory: directory)
        let image = try XCTUnwrap(Bitmap(w: 600, h: 300).cgImage())
        let entry = log.add(itemID: "glass-jar", stream: .glass, cutout: image)
        let url = try XCTUnwrap(log.thumbnailURL(for: entry))
        XCTAssertTrue(FileManager.default.fileExists(atPath: url.path))
        let source = try XCTUnwrap(CGImageSourceCreateWithURL(url as CFURL, nil))
        let saved = try XCTUnwrap(CGImageSourceCreateImageAtIndex(source, 0, nil))
        XCTAssertEqual(max(saved.width, saved.height), 240)
        log.clear()
        XCTAssertFalse(FileManager.default.fileExists(atPath: url.path))
    }

    func testLogKeepsOnlyTheLimit() {
        let log = LensLog(directory: folder())
        for index in 0..<(LensLog.limit + 5) { log.add(itemID: "item-\(index)", stream: .rubbish, cutout: nil) }
        XCTAssertEqual(log.entries.count, LensLog.limit)
        XCTAssertEqual(log.entries.first?.itemID, "item-\(LensLog.limit + 4)")
    }
}
