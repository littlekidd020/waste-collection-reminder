import Foundation

// The catalogue as it is stored in `Resources/catalog.json`. Every word a person reads lives in the
// `text` table, keyed, with one value per language; everything else refers to text by key. A translator
// fills in `text` and never touches a rule. See NOTES.md for the data model and how to add a thing.

/// Where a part goes, before the household is known. Resolved per household by `Catalog.resolve`.
enum StreamClass: String, Codable, CaseIterable {
    /// The glass stream if the household has one, otherwise recycling.
    case glass
    case recycling
    /// Food scraps, otherwise organics, otherwise rubbish with a sentence saying so.
    case food
    /// Garden waste, otherwise organics, otherwise no kerbside bin.
    case garden
    case rubbish
    /// No kerbside bin: the part names a drop-off.
    case none
}

struct CatalogFile: Decodable {
    var version: Int
    var reviewed: String
    var fallbacks: Fallbacks
    var sources: [SourceRow]
    var dropOffs: [DropOffRow]
    var groups: [GroupRow]
    var questions: [QuestionRow]
    var items: [ItemRow]
    var text: [String: [String: String]]
}

struct Fallbacks: Decodable {
    struct Row: Decodable {
        var `do`: String
        var rule: String?
        var sources: [String]?
        var dropOff: String?
    }
    /// A food part in a household with no food scraps and no organics: rubbish, with this sentence and rule.
    var food: Row
    /// A garden part in a household with no garden waste and no organics: no bin, this sentence and rule.
    var garden: Row
    /// Any part whose stream the household does not have: no bin, this sentence, the part's own rule.
    var missing: Row
}

struct SourceRow: Decodable { var id: String; var title: String; var url: String? }
struct DropOffRow: Decodable { var id: String; var name: String; var link: String? }
struct GroupRow: Decodable { var id: String; var name: String }
struct QuestionRow: Decodable { var id: String; var text: String; var sources: [String] }

struct ItemRow: Decodable {
    var id: String
    var group: String
    /// Text key of the name.
    var name: String
    /// Text key of the search words: a comma-separated list per language.
    var search: String
    /// English phrases describing how the thing looks, for an image-text recogniser (Phase 2). Never shown.
    var prompts: [String]
    /// Stock Vision labels that mean this thing.
    var labels: [String]
    /// Stock Vision labels that mean this thing among others; they count for less.
    var broadLabels: [String]
    var outcome: OutcomeNode
}

struct PartRow: Decodable {
    var id: String
    /// Text key of the part's name. Absent for a one-part thing, which takes the item's name.
    var name: String?
    var bin: StreamClass
    var dropOff: String?
    /// Text key of the one thing to do first.
    var `do`: String
    /// Text key of the rule line.
    var rule: String
    /// Source ids, the one shown first.
    var sources: [String]
    /// Absent for a destination a source states. "guide-aligned": the bin is the one the app's guide names, and
    /// the national route is offered as `alternative`. "elimination": excluded from recycling by the standard,
    /// taken by no other kerbside bin, so rubbish; allowed only for a short fixed list (see NOTES.md).
    var basis: String?
    /// A drop-off offered beside a kerbside bin, such as a caps and lids drop-off beside rubbish.
    var alternative: String?
}

/// Either the parts of a verdict, or a yes-or-no question with an outcome for each answer.
indirect enum OutcomeNode: Decodable {
    case parts([PartRow])
    case ask(question: String, yes: OutcomeNode, no: OutcomeNode)

    private enum Keys: String, CodingKey { case parts, ask, yes, no }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: Keys.self)
        if let question = try container.decodeIfPresent(String.self, forKey: .ask) {
            self = .ask(question: question,
                        yes: try container.decode(OutcomeNode.self, forKey: .yes),
                        no: try container.decode(OutcomeNode.self, forKey: .no))
        } else {
            self = .parts(try container.decode([PartRow].self, forKey: .parts))
        }
    }

    /// Every list of parts reachable from here, with the answers that reach it.
    func leaves(_ answers: [String: Bool] = [:]) -> [([String: Bool], [PartRow])] {
        switch self {
        case .parts(let parts): return [(answers, parts)]
        case .ask(let question, let yes, let no):
            var a = answers, b = answers
            a[question] = true; b[question] = false
            return yes.leaves(a) + no.leaves(b)
        }
    }

    var questionIDs: [String] {
        switch self {
        case .parts: return []
        case .ask(let question, let yes, let no): return [question] + yes.questionIDs + no.questionIDs
        }
    }
}

/// The loaded catalogue: the rows plus the public values built from them.
final class Catalog: @unchecked Sendable {
    let file: CatalogFile
    let groups: [LensGroup]
    let items: [LensItem]
    let itemRows: [String: ItemRow]
    let sources: [String: LensSource]
    let dropOffs: [String: LensDropOff]
    let questions: [String: LensQuestion]
    /// Everything `validate()` found wrong. Empty for a good catalogue; the tests require that.
    private(set) var problems: [String] = []

    static func loadBundled() -> Catalog {
        do {
            guard let url = Bundle.module.url(forResource: "catalog", withExtension: "json") else {
                throw CocoaError(.fileNoSuchFile)
            }
            return try Catalog(data: Data(contentsOf: url))
        } catch {
            // The catalogue ships inside the package and is checked by the tests, so this is a build fault.
            preconditionFailure("LensCore: catalog.json could not be read: \(error)")
        }
    }

    init(data: Data) throws {
        let file = try JSONDecoder().decode(CatalogFile.self, from: data)
        self.file = file
        func text(_ key: String) -> LensText { LensText(file.text[key] ?? ["en": ""]) }
        groups = file.groups.map { LensGroup(id: $0.id, name: text($0.name)) }
        items = file.items.map { LensItem(id: $0.id, name: text($0.name), groupID: $0.group) }
        itemRows = Dictionary(file.items.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        sources = Dictionary(file.sources.map { ($0.id, LensSource(id: $0.id, title: text($0.title), url: $0.url.flatMap(URL.init(string:)))) },
                             uniquingKeysWith: { first, _ in first })
        dropOffs = Dictionary(file.dropOffs.map { ($0.id, LensDropOff(id: $0.id, name: text($0.name), link: $0.link.flatMap(URL.init(string:)))) },
                              uniquingKeysWith: { first, _ in first })
        questions = Dictionary(file.questions.map { ($0.id, LensQuestion(id: $0.id, text: text($0.text))) },
                               uniquingKeysWith: { first, _ in first })
        problems = validate()
    }

    func text(_ key: String) -> LensText { LensText(file.text[key] ?? ["en": ""]) }

    // MARK: Rules

    func outcome(for item: LensItem, household: LensHousehold, answers: [String: Bool]) -> LensOutcome {
        guard let row = itemRows[item.id] else {
            // A thing from somewhere else: say only that it is not known here.
            return .verdict(LensVerdict(item: item, parts: [missingPart(name: item.name, rule: nil)]))
        }
        var node = row.outcome
        while case .ask(let question, let yes, let no) = node {
            guard let answer = answers[question] else {
                return .question(questions[question] ?? LensQuestion(id: question, text: LensText(en: question)))
            }
            node = answer ? yes : no
        }
        guard case .parts(let rows) = node else { preconditionFailure() }
        return .verdict(LensVerdict(item: item, parts: rows.map { resolve($0, item: item, household: household) }))
    }

    func rule(_ key: String, _ sourceIDs: [String]) -> LensRule {
        let source = sourceIDs.first.flatMap { sources[$0] } ?? LensSource(id: "unknown", title: LensText(en: "Unknown source"))
        return LensRule(line: text(key), source: source)
    }

    /// One part of a thing in one household.
    func resolve(_ row: PartRow, item: LensItem, household: LensHousehold) -> LensPart {
        let name = row.name.map(text) ?? item.name
        let streams = household.streams
        let ownRule = rule(row.rule, row.sources)
        func part(_ destination: LensDestination, _ doKey: String, _ rule: LensRule) -> LensPart {
            // A kerbside destination the household does not have is no destination at all.
            if case .bin(let stream) = destination, !streams.contains(stream) { return missingPart(name: name, rule: ownRule, id: row.id) }
            return LensPart(id: row.id, name: name, destination: destination, instruction: text(doKey), rule: rule)
        }
        switch row.bin {
        case .glass: return part(.bin(streams.contains(.glass) ? .glass : .recycling), row.do, ownRule)
        case .recycling: return part(.bin(.recycling), row.do, ownRule)
        case .rubbish: return part(.bin(.rubbish), row.do, ownRule)
        case .food:
            if streams.contains(.foodScraps) { return part(.bin(.foodScraps), row.do, ownRule) }
            if streams.contains(.organics) { return part(.bin(.organics), row.do, ownRule) }
            let fallback = file.fallbacks.food
            return part(.bin(.rubbish), fallback.do, fallback.rule.map { rule($0, fallback.sources ?? []) } ?? ownRule)
        case .garden:
            if streams.contains(.gardenWaste) { return part(.bin(.gardenWaste), row.do, ownRule) }
            if streams.contains(.organics) { return part(.bin(.organics), row.do, ownRule) }
            let fallback = file.fallbacks.garden
            return part(.noBin(dropOff(fallback.dropOff)), fallback.do, fallback.rule.map { rule($0, fallback.sources ?? []) } ?? ownRule)
        case .none:
            return part(.noBin(dropOff(row.dropOff)), row.do, ownRule)
        }
    }

    private func dropOff(_ id: String?) -> LensDropOff {
        id.flatMap { dropOffs[$0] } ?? LensDropOff(id: "council", name: LensText(en: "Ask your council"))
    }

    private func missingPart(name: LensText, rule ownRule: LensRule?, id: String = "main") -> LensPart {
        let fallback = file.fallbacks.missing
        let rule = ownRule ?? LensRule(line: text(fallback.do), source: sources["app-guide"] ?? LensSource(id: "app-guide", title: LensText(en: "Bin Day NZ")))
        return LensPart(id: id, name: name, destination: .noBin(dropOff(fallback.dropOff)), instruction: text(fallback.do), rule: rule)
    }

    // MARK: Labels

    /// Vision label to the things it means, with the weight it carries for each (1 for a thing's own label,
    /// `Thresholds.broadLabelWeight` for a broad one).
    lazy var labelIndex: [String: [(itemID: String, weight: Double)]] = {
        var index: [String: [(itemID: String, weight: Double)]] = [:]
        for row in file.items {
            for label in row.labels { index[label, default: []].append((row.id, 1)) }
            for label in row.broadLabels { index[label, default: []].append((row.id, Thresholds.broadLabelWeight)) }
        }
        return index
    }()

    func prompts(itemID: String) -> [String] { itemRows[itemID]?.prompts ?? [] }

    /// The row behind one part of a thing, for the answers given.
    func partRow(itemID: String, partID: String, answers: [String: Bool]) -> PartRow? {
        guard let row = itemRows[itemID] else { return nil }
        let leaf = row.outcome.leaves().first { leaf in leaf.0.allSatisfy { answers[$0.key] == $0.value } }
        return leaf?.1.first { $0.id == partID }
    }

    // MARK: Validation

    static let placeholderWords = ["todo", "tbd", "fixme", "placeholder", "lorem", "xxx", "???"]
    static let sentenceLimit = 75
    static let bases: Set<String> = ["guide-aligned", "elimination", "noRule"]
    static let noRuleGroup = "norule"

    /// Structural checks: ids unique, keys resolve, every part has a rule line and a source, sentences short.
    func validate() -> [String] {
        var found: [String] = []
        func unique(_ ids: [String], _ what: String) {
            var seen = Set<String>()
            for id in ids where !seen.insert(id).inserted { found.append("duplicate \(what) id \(id)") }
        }
        unique(file.items.map(\.id), "item"); unique(file.groups.map(\.id), "group"); unique(file.sources.map(\.id), "source")
        unique(file.dropOffs.map(\.id), "drop-off"); unique(file.questions.map(\.id), "question")

        func key(_ key: String, _ context: String) {
            guard let values = file.text[key] else { return found.append("\(context): text key \(key) is missing") }
            guard let en = values["en"], !en.trimmingCharacters(in: .whitespaces).isEmpty else { return found.append("\(context): \(key) has no English") }
            for value in values.values {
                let lower = value.lowercased()
                if let word = Self.placeholderWords.first(where: { lower.contains($0) }) { found.append("\(context): \(key) holds placeholder text '\(word)'") }
            }
        }
        func sourceIDs(_ ids: [String], _ context: String) {
            if ids.isEmpty { found.append("\(context): no source") }
            for id in ids where sources[id] == nil { found.append("\(context): unknown source \(id)") }
        }
        func sentence(_ key: String, _ context: String) {
            guard let en = file.text[key]?["en"] else { return }
            if en.count > Self.sentenceLimit { found.append("\(context): sentence over \(Self.sentenceLimit) characters: \(en)") }
            if en.contains("!") { found.append("\(context): exclamation mark in \(en)") }
        }
        for row in file.sources { key(row.title, "source \(row.id)") }
        for row in file.dropOffs { key(row.name, "drop-off \(row.id)") }
        for row in file.groups { key(row.name, "group \(row.id)") }
        for row in file.questions { key(row.text, "question \(row.id)"); sourceIDs(row.sources, "question \(row.id)") }
        for (name, row) in [("food", file.fallbacks.food), ("garden", file.fallbacks.garden), ("missing", file.fallbacks.missing)] {
            key(row.do, "fallback \(name)"); sentence(row.do, "fallback \(name)")
            if let rule = row.rule { key(rule, "fallback \(name)"); sourceIDs(row.sources ?? [], "fallback \(name)") }
            if let id = row.dropOff, dropOffs[id] == nil { found.append("fallback \(name): unknown drop-off \(id)") }
        }
        let groupIDs = Set(file.groups.map(\.id))
        for row in file.items {
            let context = "item \(row.id)"
            if !groupIDs.contains(row.group) { found.append("\(context): unknown group \(row.group)") }
            key(row.name, context); key(row.search, context)
            if !(2...4).contains(row.prompts.count) { found.append("\(context): needs two to four recognition prompts") }
            for question in row.outcome.questionIDs where questions[question] == nil { found.append("\(context): unknown question \(question)") }
            for (_, parts) in row.outcome.leaves() {
                if parts.isEmpty { found.append("\(context): a branch has no parts") }
                if parts.first?.id != "main" { found.append("\(context): the first part must be main") }
                unique(parts.map(\.id), "\(context) part")
                for part in parts {
                    let partContext = "\(context) part \(part.id)"
                    key(part.do, partContext); key(part.rule, partContext); sentence(part.do, partContext)
                    if let name = part.name { key(name, partContext) }
                    sourceIDs(part.sources, partContext)
                    if part.bin == .none {
                        if let id = part.dropOff { if dropOffs[id] == nil { found.append("\(partContext): unknown drop-off \(id)") } }
                        else { found.append("\(partContext): no bin and no drop-off") }
                    } else if part.dropOff != nil { found.append("\(partContext): a drop-off on a kerbside part") }
                    if let basis = part.basis, !Self.bases.contains(basis) { found.append("\(partContext): unknown basis \(basis)") }
                    if part.basis == "elimination", part.bin != .rubbish { found.append("\(partContext): elimination must mean rubbish") }
                    if (part.basis == "noRule") != (row.group == Self.noRuleGroup) { found.append("\(partContext): no-rule things and the no-rule group go together") }
                    if part.basis == "noRule", part.bin != .none || part.dropOff != "council" || part.alternative != nil {
                        found.append("\(partContext): a no-rule thing can carry no bin, only the ask-your-council drop-off")
                    }
                    if let id = part.alternative {
                        if dropOffs[id] == nil { found.append("\(partContext): unknown alternative \(id)") }
                        if part.bin == .none { found.append("\(partContext): an alternative on a no-bin part") }
                    }
                }
            }
        }
        return found
    }
}
