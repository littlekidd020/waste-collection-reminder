import XCTest
import CoreGraphics
import ImageIO
@testable import LensCore

/// The embedding recogniser and its label table. Accuracy is measured with `lens-eval score`, not here.
final class ModelTests: XCTestCase {
    let engine = LensEngine.shared

    func testTheLabelTableMatchesTheCatalogue() throws {
        let table = try XCTUnwrap(LabelTable.loadBundled(), "LensLabels.json and LensLabels.f32 must be in Model/")
        let thingRows = table.index.ids.filter { !$0.hasPrefix("_") }
        XCTAssertEqual(thingRows, engine.items.map(\.id), "rebuild the table with Tools/model/embed_labels.py")
        XCTAssertEqual(table.index.promptsSHA256, LabelTable.promptsHash(engine.catalog),
                       "a thing's prompts changed: rebuild the table with Tools/model/embed_labels.py")
        XCTAssertEqual(Set(table.index.nothingRows), Set(table.index.ids.indices.filter { table.index.ids[$0].hasPrefix("_") }))
        XCTAssertGreaterThanOrEqual(table.index.nothingRows.count, 8)
        XCTAssertEqual(table.index.dim, 512)
        for row in 0..<table.index.rows {
            let norm = (0..<table.index.dim).reduce(Float(0)) { $0 + pow(table.values[row * table.index.dim + $1], 2) }
            XCTAssertEqual(norm, 1, accuracy: 1e-3)
        }
    }

    func testTheEmbeddingRecogniserLoadsAndPassesItsCheck() throws {
        let recognizer = try XCTUnwrap(EmbeddingRecognizer(engine: engine))
        XCTAssertTrue(recognizer.isUsable, recognizer.check)
        XCTAssertTrue(recognizer.check.contains("passed"))
        #if !targetEnvironment(simulator)
        XCTAssertTrue(engine.makeRecognizer() is EmbeddingRecognizer, "makeRecognizer() should prefer the model")
        #endif
    }

    func testTheModelNamesTheBenchJarInItsTopThree() async throws {
        let url = VisionTests.bench.appendingPathComponent("photo-jar.jpg")
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil), let image = CGImageSourceCreateImageAtIndex(source, 0, nil) else {
            throw XCTSkip("no bench photo")
        }
        let recognizer = try XCTUnwrap(EmbeddingRecognizer(engine: engine))
        try XCTSkipUnless(recognizer.isUsable, recognizer.check)
        let reading = try await recognizer.read(image)
        XCTAssertTrue(reading.guesses.prefix(3).contains { $0.item.id == "glass-jar" }, reading.guesses.map(\.item.id).description)
    }

    func testABlankFrameNeverReadsAsSure() async throws {
        let recognizer = try XCTUnwrap(EmbeddingRecognizer(engine: engine))
        try XCTSkipUnless(recognizer.isUsable, recognizer.check)
        for shade: UInt8 in [0, 128, 255] {
            var bitmap = Bitmap(w: 256, h: 256)
            for i in stride(from: 0, to: bitmap.px.count, by: 4) { bitmap.px[i] = shade; bitmap.px[i + 1] = shade; bitmap.px[i + 2] = shade; bitmap.px[i + 3] = 255 }
            let reading = try await recognizer.read(try XCTUnwrap(bitmap.cgImage()))
            var tracker = engine.makeTracker(household: LensHousehold(streams: [.rubbish, .recycling]))
            var last = LensReading.searching
            for step in 0..<6 { last = tracker.add(reading, at: Double(step) * 0.25) }
            if case .sure(let item) = last { XCTFail("a blank frame (shade \(shade)) read as \(item.id)") }
        }
    }

    func testNoRuleThingsNeverCarryABin() {
        let households = [LensHousehold(streams: Set(LensStream.allCases)), LensHousehold(streams: [.rubbish, .recycling])]
        var count = 0
        for row in engine.catalog.file.items {
            let isNoRule = row.group == Catalog.noRuleGroup
            for (answers, parts) in row.outcome.leaves() {
                for part in parts where part.basis == "noRule" || isNoRule {
                    XCTAssertTrue(isNoRule && part.basis == "noRule", "\(row.id): no-rule basis and group go together")
                    XCTAssertEqual(part.bin, .none, row.id)
                    XCTAssertEqual(part.dropOff, "council", row.id)
                    XCTAssertNil(part.alternative, row.id)
                }
                guard isNoRule, let item = engine.item(id: row.id) else { continue }
                count += 1
                XCTAssertEqual(engine.basis(for: item, partID: "main", answers: answers), .noRule)
                for household in households {
                    guard case .verdict(let verdict) = engine.outcome(for: item, household: household, answers: answers) else { return XCTFail(row.id) }
                    XCTAssertTrue(verdict.isNoBin, row.id)
                    XCTAssertTrue(verdict.parts.allSatisfy { $0.destination.stream == nil }, row.id)
                    XCTAssertEqual(verdict.parts[0].instruction.en, "No official rule found for this. Check with your council.")
                }
            }
        }
        XCTAssertGreaterThanOrEqual(count, 30)
        XCTAssertEqual(engine.groups.last?.id, Catalog.noRuleGroup, "the no-rule group comes last")
    }

    func testLicencesShip() {
        let licences = engine.licences
        XCTAssertEqual(licences.count, 2)
        for licence in licences { XCTAssertTrue(licence.text.contains("Permission is hereby granted"), licence.title) }
    }

    /// Prints the self-test on whatever runs the tests: the Mac, or the Simulator via xcodebuild.
    func testSelfTestReportOnThisPlatform() {
        let report = engine.selfTestReport()
        print(report)
        XCTAssertTrue(report.contains("embedding model:"))
        XCTAssertTrue(report.contains("label table matches"))
    }
}
