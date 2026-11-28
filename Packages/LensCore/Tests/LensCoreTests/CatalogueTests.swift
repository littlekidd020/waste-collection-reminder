import XCTest
@testable import LensCore

final class CatalogueTests: XCTestCase {
    let engine = LensEngine.shared
    var file: CatalogFile { engine.catalog.file }

    func testCatalogueHasNoProblems() {
        XCTAssertEqual(engine.catalogueProblems, [], engine.catalogueProblems.joined(separator: "\n"))
    }

    func testSizeIsInScope() {
        let ruled = engine.items.filter { $0.groupID != Catalog.noRuleGroup }
        XCTAssertTrue((90...130).contains(ruled.count), "\(ruled.count) things with a rule")
        XCTAssertGreaterThanOrEqual(engine.items.count - ruled.count, 30, "no-rule things")
        XCTAssertLessThanOrEqual(file.questions.count, 8, "questions should stay a handful")
    }

    func testIDsAreUnique() {
        XCTAssertEqual(Set(engine.items.map(\.id)).count, engine.items.count)
        XCTAssertEqual(Set(engine.groups.map(\.id)).count, engine.groups.count)
        XCTAssertEqual(Set(file.sources.map(\.id)).count, file.sources.count)
        XCTAssertEqual(Set(file.dropOffs.map(\.id)).count, file.dropOffs.count)
        XCTAssertEqual(Set(file.questions.map(\.id)).count, file.questions.count)
    }

    func testEveryItemHasANameAGroupAndSearchWords() {
        for item in engine.items {
            XCTAssertFalse(item.name.en.isEmpty, item.id)
            XCTAssertNotNil(engine.group(id: item.groupID), item.id)
            XCTAssertFalse((file.text[engine.catalog.itemRows[item.id]!.search]?["en"] ?? "").isEmpty, item.id)
        }
    }

    func testEveryGroupDropOffAndQuestionIsUsed() {
        let rows = file.items
        for group in engine.groups { XCTAssertTrue(engine.items.contains { $0.groupID == group.id }, "group \(group.id) is empty") }
        let used = Set(rows.flatMap { $0.outcome.leaves().flatMap { $0.1.flatMap { [$0.dropOff, $0.alternative].compactMap { $0 } } } })
            .union([file.fallbacks.garden.dropOff, file.fallbacks.missing.dropOff].compactMap { $0 })
        for dropOff in file.dropOffs { XCTAssertTrue(used.contains(dropOff.id), "drop-off \(dropOff.id) is never used") }
        let asked = Set(rows.flatMap(\.outcome.questionIDs))
        for question in file.questions { XCTAssertTrue(asked.contains(question.id), "question \(question.id) is never asked") }
    }

    func testEveryCitedSourceExistsAndEverySourceIsCited() {
        let cited = Set(file.items.flatMap { $0.outcome.leaves().flatMap { $0.1.flatMap(\.sources) } } + file.questions.flatMap(\.sources))
        for id in cited { XCTAssertNotNil(engine.catalog.sources[id], "unknown source \(id)") }
        for source in file.sources { XCTAssertTrue(cited.contains(source.id), "source \(source.id) is never cited") }
        for source in engine.sources where !["app-guide", "no-rule"].contains(source.id) { XCTAssertNotNil(source.url, "source \(source.id) has no link") }
    }

    func testSentencesArePlainAndShort() {
        for (key, values) in file.text where key.hasPrefix("do.") {
            let en = values["en"] ?? ""
            XCTAssertLessThanOrEqual(en.count, Catalog.sentenceLimit, en)
            XCTAssertFalse(en.contains("!"), en)
            XCTAssertTrue(en.hasSuffix("."), "\(key) should end with a full stop: \(en)")
        }
        for (key, values) in file.text where key.hasPrefix("question.") {
            XCTAssertTrue(values["en"]?.hasSuffix("?") == true, key)
        }
    }

    func testNoPlaceholderTextAnywhere() {
        for (key, values) in file.text {
            for value in values.values {
                let lower = value.lowercased()
                XCTAssertFalse(value.trimmingCharacters(in: .whitespaces).isEmpty, key)
                for word in Catalog.placeholderWords { XCTAssertFalse(lower.contains(word), "\(key): \(value)") }
            }
        }
    }

    func testNewZealandSpelling() {
        let american = ["color", "recycle bin", "garbage", "trash", "diaper", "flashlight", "aluminum", "yogurt ", "favor", "center"]
        for (key, values) in file.text where !key.hasPrefix("search.") {
            let lower = (values["en"] ?? "").lowercased()
            for word in american { XCTAssertFalse(lower.contains(word), "\(key): \(lower)") }
        }
    }

    func testEveryTextKeyIsUsed() {
        var used = Set<String>()
        for row in file.sources { used.insert(row.title) }
        for row in file.dropOffs { used.insert(row.name) }
        for row in file.groups { used.insert(row.name) }
        for row in file.questions { used.insert(row.text) }
        for row in [file.fallbacks.food, file.fallbacks.garden, file.fallbacks.missing] { used.insert(row.do); row.rule.map { used.insert($0) } }
        for row in file.items {
            used.insert(row.name); used.insert(row.search)
            for (_, parts) in row.outcome.leaves() { for part in parts { used.insert(part.do); used.insert(part.rule); part.name.map { used.insert($0) } } }
        }
        XCTAssertEqual(Set(file.text.keys).subtracting(used).sorted(), [])
        XCTAssertEqual(used.subtracting(file.text.keys).sorted(), [])
    }

    func testRecognitionPromptsAreShortEnglishPhrases() {
        for row in file.items {
            XCTAssertTrue((2...4).contains(row.prompts.count), row.id)
            for prompt in row.prompts { XCTAssertLessThanOrEqual(prompt.count, 60, prompt); XCTAssertFalse(prompt.isEmpty) }
        }
    }

    func testNoRetailersOrBrandsInWhatPeopleRead() {
        let brands = ["bunnings", "mitre 10", "resene", "dulux", "expol", "re:mobile", "noel leeming", "lions club", "terracycle",
                      "h&m", "icebreaker", "tech collect", "tyrewise", "packaging forum", "saveboard", "tetra pak", "mecca", "sephora", "stebbing"]
        for (key, values) in file.text where !key.hasPrefix("search.") && !key.hasPrefix("source.") {
            let lower = (values["en"] ?? "").lowercased()
            for brand in brands { XCTAssertFalse(lower.contains(brand), "\(key): \(lower)") }
        }
    }

    func testDropOffsLinkTheMinistryPage() {
        for dropOff in engine.dropOffs where dropOff.link != nil {
            XCTAssertEqual(dropOff.link?.host, "environment.govt.nz", dropOff.id)
        }
    }

    func testTheUIFixtureIDsStillExist() {
        // The Sort tab was first built against these ids.
        for id in ["glass-jar", "ceramic-mug", "mobile-phone", "banana-skin", "clear-plastic"] { XCTAssertNotNil(engine.item(id: id), id) }
    }
}
