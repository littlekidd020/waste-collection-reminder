import XCTest
@testable import LensCore

final class VerdictTests: XCTestCase {
    let engine = LensEngine.shared

    /// Rubbish and recycling, with and without each of glass, food scraps, organics and garden waste.
    static let households: [LensHousehold] = {
        let optional: [LensStream] = [.glass, .foodScraps, .organics, .gardenWaste]
        return (0..<(1 << optional.count)).map { mask in
            var streams: Set<LensStream> = [.rubbish, .recycling]
            for (bit, stream) in optional.enumerated() where mask & (1 << bit) != 0 { streams.insert(stream) }
            return LensHousehold(streams: streams)
        }
    }()

    /// Every verdict reachable for a thing, with the answers that reach it. Fails on a question that repeats.
    func verdicts(_ item: LensItem, _ household: LensHousehold, _ answers: [String: Bool] = [:], file: StaticString = #filePath, line: UInt = #line) -> [([String: Bool], LensVerdict)] {
        switch engine.outcome(for: item, household: household, answers: answers) {
        case .verdict(let verdict): return [(answers, verdict)]
        case .question(let question):
            XCTAssertNil(answers[question.id], "\(item.id) asked \(question.id) twice", file: file, line: line)
            guard answers[question.id] == nil else { return [] }
            var yes = answers, no = answers
            yes[question.id] = true; no[question.id] = false
            return verdicts(item, household, yes) + verdicts(item, household, no)
        }
    }

    func testEveryThingReachesAVerdictInEverySensibleHousehold() {
        for household in Self.households {
            for item in engine.items {
                let all = verdicts(item, household)
                XCTAssertFalse(all.isEmpty, item.id)
                for (_, verdict) in all {
                    XCTAssertFalse(verdict.parts.isEmpty, item.id)
                    XCTAssertEqual(verdict.parts.first?.id, "main", item.id)
                    XCTAssertEqual(verdict.item, item)
                    for part in verdict.parts {
                        if let stream = part.destination.stream { XCTAssertTrue(household.streams.contains(stream), "\(item.id) sent to \(stream) it lacks") }
                        XCTAssertFalse(part.instruction.en.isEmpty, item.id)
                        XCTAssertFalse(part.rule.line.en.isEmpty, item.id)
                        XCTAssertNotEqual(part.rule.source.id, "unknown", item.id)
                        XCTAssertFalse(part.name.en.isEmpty, item.id)
                    }
                }
            }
        }
    }

    func testAHouseholdWithoutRecyclingOrRubbishStillGetsAnAnswer() {
        for streams in [Set<LensStream>([.rubbish]), [.recycling], []] {
            let household = LensHousehold(streams: streams)
            for item in engine.items {
                for (_, verdict) in verdicts(item, household) {
                    for part in verdict.parts {
                        if let stream = part.destination.stream { XCTAssertTrue(streams.contains(stream), item.id) }
                        else if case .noBin(let dropOff) = part.destination, dropOff.id == "council" {
                            XCTAssertFalse(part.instruction.en.isEmpty)
                        }
                    }
                }
            }
        }
    }

    func testEveryQuestionAnswersBothWaysToDifferentVerdicts() {
        let household = LensHousehold(streams: [.rubbish, .recycling, .glass, .foodScraps])
        var asked = Set<String>()
        func explore(_ item: LensItem, _ answers: [String: Bool]) {
            guard case .question(let question) = engine.outcome(for: item, household: household, answers: answers) else { return }
            asked.insert(question.id)
            var yes = answers, no = answers
            yes[question.id] = true; no[question.id] = false
            let yesParts = verdicts(item, household, yes).map(\.1.parts)
            let noParts = verdicts(item, household, no).map(\.1.parts)
            XCTAssertFalse(yesParts.isEmpty || noParts.isEmpty, "\(item.id): \(question.id) leads nowhere")
            XCTAssertNotEqual(yesParts, noParts, "\(item.id): \(question.id) makes no difference")
            explore(item, yes); explore(item, no)
        }
        for item in engine.items { explore(item, [:]) }
        XCTAssertEqual(asked, Set(engine.catalog.file.questions.map(\.id)))
    }

    private func verdict(_ id: String, _ streams: Set<LensStream>, _ answers: [String: Bool] = [:]) throws -> LensVerdict {
        let item = try XCTUnwrap(engine.item(id: id))
        guard case .verdict(let verdict) = engine.outcome(for: item, household: LensHousehold(streams: streams), answers: answers) else {
            throw XCTSkip("\(id) asked a question")
        }
        return verdict
    }

    func testGlassGoesToTheGlassStreamOnlyWhereThereIsOne() throws {
        XCTAssertEqual(try verdict("glass-jar", [.rubbish, .recycling, .glass]).parts.first?.destination, .bin(.glass))
        XCTAssertEqual(try verdict("glass-jar", [.rubbish, .recycling]).parts.first?.destination, .bin(.recycling))
    }

    func testAJarIsSplitAndItsLidStaysOutOfRecycling() throws {
        let jar = try verdict("glass-jar", [.rubbish, .recycling])
        XCTAssertTrue(jar.isSplit)
        XCTAssertFalse(jar.isNoBin)
        XCTAssertEqual(jar.parts[1].destination, .bin(.rubbish))
        XCTAssertEqual(jar.parts[1].rule.source.id, "s2")
        let item = engine.item(id: "glass-jar")!
        XCTAssertEqual(engine.alternativeDropOff(for: item, partID: "lid")?.id, "caps-lids")
        XCTAssertEqual(engine.basis(for: item, partID: "lid"), .guideAligned)
        XCTAssertEqual(engine.basis(for: item, partID: "main"), .stated)
        XCTAssertTrue(engine.sources(for: item, partID: "lid").map(\.id).contains("app-guide"))
    }

    func testFoodFallsBackToOrganicsThenRubbishWithASentence() throws {
        XCTAssertEqual(try verdict("banana-skin", [.rubbish, .recycling, .foodScraps, .organics]).parts[0].destination, .bin(.foodScraps))
        XCTAssertEqual(try verdict("banana-skin", [.rubbish, .recycling, .organics]).parts[0].destination, .bin(.organics))
        let none = try verdict("banana-skin", [.rubbish, .recycling])
        XCTAssertEqual(none.parts[0].destination, .bin(.rubbish))
        XCTAssertTrue(none.parts[0].instruction.en.contains("no food scraps collection"))
        XCTAssertEqual(none.parts[0].rule.source.id, "app-guide")
    }

    func testGardenFallsBackToOrganicsThenNoBin() throws {
        XCTAssertEqual(try verdict("grass-clippings", [.rubbish, .recycling, .gardenWaste, .organics]).parts[0].destination, .bin(.gardenWaste))
        XCTAssertEqual(try verdict("grass-clippings", [.rubbish, .recycling, .organics]).parts[0].destination, .bin(.organics))
        let none = try verdict("grass-clippings", [.rubbish, .recycling, .foodScraps])
        XCTAssertTrue(none.isNoBin)
        XCTAssertTrue(none.parts[0].instruction.en.contains("Check with your council"))
    }

    func testANoBinThingNamesItsDropOffAndLink() throws {
        let phone = try verdict("mobile-phone", [.rubbish, .recycling])
        XCTAssertTrue(phone.isNoBin)
        guard case .noBin(let dropOff) = phone.parts[0].destination else { return XCTFail() }
        XCTAssertEqual(dropOff.id, "phones")
        XCTAssertNotNil(dropOff.link)
        let battery = try verdict("aa-battery", [.rubbish, .recycling])
        XCTAssertEqual(battery.parts[0].destination, .noBin(engine.dropOffs.first { $0.id == "batteries" }!))
    }

    func testSoftPlasticQuestionDecidesClearPlastic() throws {
        let item = try XCTUnwrap(engine.item(id: "clear-plastic"))
        let household = LensHousehold(streams: [.rubbish, .recycling])
        guard case .question(let first) = engine.outcome(for: item, household: household) else { return XCTFail() }
        XCTAssertEqual(first.id, "scrunch")
        let soft = try verdict("clear-plastic", household.streams, ["scrunch": true])
        XCTAssertEqual(soft.parts[0].destination, .bin(.rubbish))
        XCTAssertEqual(engine.alternativeDropOff(for: item, partID: "main", answers: ["scrunch": true])?.id, "soft-plastics")
        guard case .question(let second) = engine.outcome(for: item, household: household, answers: ["scrunch": false]) else { return XCTFail() }
        XCTAssertEqual(second.id, "resin")
        XCTAssertEqual(try verdict("clear-plastic", household.streams, ["scrunch": false, "resin": true]).parts[0].destination, .bin(.recycling))
        XCTAssertEqual(try verdict("clear-plastic", household.streams, ["scrunch": false, "resin": false]).parts[0].destination, .bin(.rubbish))
    }

    func testRulesNeverSendLidsOrSoftPlasticsToRecycling() {
        let household = LensHousehold(streams: [.rubbish, .recycling, .glass])
        for item in engine.items {
            for (_, verdict) in verdicts(item, household) {
                for part in verdict.parts where part.id == "lid" || part.id == "liner" {
                    // Tethered caps go with their bottle as one part, so a "lid" part is always a loose one.
                    XCTAssertNotEqual(part.destination, .bin(.recycling), "\(item.id) \(part.id)")
                }
                if item.groupID == "soft" { XCTAssertNotEqual(verdict.parts[0].destination, .bin(.recycling), item.id) }
            }
        }
    }

    func testAllSourcesOfAPartAreAvailable() throws {
        let jar = try XCTUnwrap(engine.item(id: "glass-jar"))
        XCTAssertEqual(engine.sources(for: jar, partID: "main").map(\.id), ["s2", "s1", "s8"])
        let bottle = try XCTUnwrap(engine.item(id: "soft-drink-bottle"))
        XCTAssertEqual(engine.sources(for: bottle, partID: "lid").first?.id, "s2")
        XCTAssertEqual(engine.alternativeDropOff(for: bottle, partID: "lid")?.id, "caps-lids")
    }

    /// Every verdict that rests on elimination, as the coordinator's fixed list allows. Adding one is a decision.
    func testEliminationIsLimitedToTheFixedList() {
        var found = Set<String>()
        for row in engine.catalog.file.items {
            for (answers, parts) in row.outcome.leaves() where parts.contains(where: { $0.basis == "elimination" }) {
                found.insert(row.id + (answers.isEmpty ? "" : " " + answers.map { "\($0.key)=\($0.value)" }.sorted().joined(separator: ",")))
            }
        }
        XCTAssertEqual(found, ["drinking-glass usable=false", "ceramic-mug usable=false", "crockery usable=false",
                               "receipt", "shredded-paper", "small-container"])
    }

    /// Guide-aligned parts go where the app's Guide says (rubbish) and cite it; lids and soft plastics and foil offer
    /// the national drop-off beside it.
    func testGuideAlignedPartsAgreeWithTheGuide() {
        for row in engine.catalog.file.items {
            for (_, parts) in row.outcome.leaves() {
                for part in parts where part.basis == "guide-aligned" {
                    XCTAssertEqual(part.bin, .rubbish, row.id)
                    XCTAssertTrue(part.sources.contains("app-guide"), row.id)
                    if row.id != "broken-glass" { XCTAssertNotNil(part.alternative, row.id) }
                }
                for part in parts where part.id == "lid" || ["lids", "pumps", "soft", "foil"].contains(part.rule.replacingOccurrences(of: "rule.", with: "")) {
                    XCTAssertEqual(part.basis, "guide-aligned", "\(row.id) \(part.id)")
                }
            }
        }
    }

    func testDrinkBottlesAskNothingAndCarryTheTetheredException() throws {
        for id in ["soft-drink-bottle", "water-bottle", "milk-bottle", "juice-bottle"] {
            let bottle = try verdict(id, [.rubbish, .recycling])
            XCTAssertEqual(bottle.parts.map(\.destination), [.bin(.recycling), .bin(.rubbish)], id)
            XCTAssertTrue(bottle.parts[1].instruction.en.contains("stays attached"), id)
        }
    }

    func testSelfTestReportNamesTheCatalogue() {
        let report = engine.selfTestReport()
        XCTAssertTrue(report.contains("\(engine.items.count) things"))
        XCTAssertTrue(report.contains("catalogue problems: none"))
    }
}

