import XCTest
@testable import LensCore

final class SearchTests: XCTestCase {
    let engine = LensEngine.shared

    func testEmptyTextReturnsEverything() {
        XCTAssertEqual(engine.search("  ", language: .en).count, engine.items.count)
    }

    func testNamePrefixComesFirst() {
        XCTAssertEqual(engine.search("glass j", language: .en).first?.id, "glass-jar")
        XCTAssertEqual(engine.search("jar", language: .en).first?.id, "glass-jar")
        XCTAssertEqual(engine.search("pizza", language: .en).first?.id, "pizza-box")
    }

    func testCaseAndDiacriticsDoNotMatter() {
        XCTAssertEqual(engine.search("NAPPY", language: .en).first?.id, "nappy")
        XCTAssertEqual(engine.search("nāppy", language: .en).first?.id, "nappy")
        XCTAssertEqual(engine.search("Pyréx", language: .en).first?.id, "ovenware")
    }

    func testSearchWordsFindThings() {
        XCTAssertTrue(engine.search("tetra", language: .en).map(\.id).contains("milk-carton"))
        XCTAssertEqual(engine.search("glad wrap", language: .en).first?.id, "cling-film")
        XCTAssertEqual(engine.search("diaper", language: .en).first?.id, "nappy")
    }

    func testPrefixMatchesBeatContainsMatches() {
        let results = engine.search("bat", language: .en).map(\.id)
        let prefix = results.firstIndex(of: "aa-battery")
        XCTAssertNotNil(prefix)
        // "Household battery" has a word starting "bat"; nothing that only contains "bat" may come before it.
        for id in results.prefix(prefix!) {
            let name = engine.item(id: id)!.name.en.lowercased()
            XCTAssertTrue(name.split(separator: " ").contains { $0.hasPrefix("bat") }, id)
        }
    }

    func testOtherLanguagesFallBackToEnglish() {
        XCTAssertEqual(engine.search("jar", language: .mi).first?.id, "glass-jar")
        XCTAssertEqual(engine.search("jar", language: .zhHans).first?.id, "glass-jar")
    }

    func testTranslatedNamesAreSearched() throws {
        let json = """
        {"version":1,"reviewed":"2026-11-14",
         "fallbacks":{"food":{"do":"d"},"garden":{"do":"d"},"missing":{"do":"d"}},
         "sources":[],"dropOffs":[],"groups":[],"questions":[],
         "items":[{"id":"a","group":"g","name":"n","search":"s","prompts":[],"labels":[],"broadLabels":[],
                   "outcome":{"parts":[]}}],
         "text":{"n":{"en":"Glass jar","mi":"Ipu karaehe"},"s":{"en":"jam jar","mi":"ipu tiamu"},"d":{"en":"Do."}}}
        """
        let engine = LensEngine(catalog: try Catalog(data: Data(json.utf8)))
        XCTAssertEqual(engine.search("karaehe", language: .mi).map(\.id), ["a"])
        XCTAssertEqual(engine.search("tiamu", language: .mi).map(\.id), ["a"])
        XCTAssertEqual(engine.search("karaehe", language: .en).map(\.id), [])
    }

    func testNoMatchIsEmpty() {
        XCTAssertTrue(engine.search("zzqx", language: .en).isEmpty)
    }
}
