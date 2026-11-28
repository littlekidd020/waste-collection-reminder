import XCTest
import Vision
import ImageIO
@testable import LensCore

/// Runs Vision on the Mac. The bench photographs are generated pictures from the round-seven prototype: these are
/// smoke tests that the pipeline runs, not evidence of accuracy. Each test skips when its photo is not on disk.
final class VisionTests: XCTestCase {
    static let bench = URL(fileURLWithPath: "/Users/kexinli/My Drive/AI Projects/waste collection reminder/docs/design/round-seven-2026-11-14/prototypes/lens/Baked")

    func photo(_ name: String) throws -> CGImage {
        let url = Self.bench.appendingPathComponent("photo-\(name).jpg")
        guard FileManager.default.fileExists(atPath: url.path),
              let source = CGImageSourceCreateWithURL(url as CFURL, nil),
              let image = CGImageSourceCreateImageAtIndex(source, 0, nil) else { throw XCTSkip("no bench photo at \(url.path)") }
        let side = min(image.width, image.height)
        return image.cropping(to: CGRect(x: (image.width - side) / 2, y: (image.height - side) / 2, width: side, height: side)) ?? image
    }

    func testEveryCatalogueLabelIsAStockVisionLabel() throws {
        let supported = Set(try VNClassifyImageRequest().supportedIdentifiers())
        for row in LensEngine.shared.catalog.file.items {
            for label in row.labels + row.broadLabels { XCTAssertTrue(supported.contains(label), "\(row.id): \(label) is not a Vision label") }
        }
    }

    override func setUpWithError() throws {
        #if targetEnvironment(simulator)
        throw XCTSkip("stock Vision and the segmenter do not run in the Simulator")
        #endif
    }

    func testTheStockRecogniserIsUsableOnTheMac() {
        let recognizer = StockRecognizer(engine: LensEngine.shared)
        XCTAssertTrue(recognizer.isUsable)
        XCTAssertTrue(recognizer.modelName.contains("VNClassifyImageRequest"))
    }

    func testTheStockRecogniserReadsTheBenchJar() async throws {
        let reading = try await StockRecognizer(engine: LensEngine.shared).read(try photo("jar"))
        XCTAssertFalse(reading.nothingInView)
        XCTAssertEqual(reading.guesses.first?.item.id, "glass-jar")
    }

    func testTheSegmenterLiftsTheBenchMug() async throws {
        let image = try photo("mug")
        let cutout = try await XCTUnwrapAsync(await LensEngine.shared.makeSegmenter().cutout(in: image, around: CGPoint(x: 0.5, y: 0.45)))
        XCTAssertGreaterThan(cutout.image.width, 50)
        XCTAssertTrue(CGRect(x: 0, y: 0, width: 1, height: 1).contains(cutout.box))
        XCTAssertFalse(cutout.outline.isEmpty)
        for loop in cutout.outline {
            XCTAssertGreaterThan(loop.count, 8)
            for point in loop { XCTAssertTrue((0...1).contains(point.x) && (0...1).contains(point.y)) }
        }
        // The outline sits around the box it came with.
        let xs = cutout.outline[0].map(\.x), ys = cutout.outline[0].map(\.y)
        XCTAssertEqual(xs.min()!, cutout.box.minX, accuracy: 0.05)
        XCTAssertEqual(ys.max()!, cutout.box.maxY, accuracy: 0.05)
        // The cut-out is see-through around the thing.
        let bitmap = try XCTUnwrap(Bitmap(cutout.image))
        XCTAssertEqual(bitmap.px[3], 0)
    }

    func testTheSegmenterReturnsNilOnABlankFrame() async throws {
        let blank = try XCTUnwrap(Bitmap(w: 256, h: 256).cgImage())
        let cutout = await LensEngine.shared.makeSegmenter().cutout(in: blank, around: CGPoint(x: 0.5, y: 0.5))
        XCTAssertNil(cutout)
    }

    private func XCTUnwrapAsync<T>(_ value: T?) async throws -> T { try XCTUnwrap(value) }
}
