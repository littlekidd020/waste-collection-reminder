import Foundation
import CoreGraphics

/// The one object the app talks to. It holds the catalogue, turns a thing into a verdict for a
/// household, and hands out the best recogniser and segmenter this device can run.
public final class LensEngine: @unchecked Sendable {
    public static let shared = LensEngine()

    public let groups: [LensGroup]
    public let items: [LensItem]
    private let itemsByID: [String: LensItem]
    let catalog: Catalog
    private let searchIndex: SearchIndex

    convenience init() {
        self.init(catalog: Catalog.loadBundled())
    }

    init(catalog: Catalog) {
        self.catalog = catalog
        groups = catalog.groups
        items = catalog.items
        itemsByID = Dictionary(items.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        searchIndex = SearchIndex(catalog: catalog)
    }

    public func item(id: String) -> LensItem? { itemsByID[id] }

    public func group(id: String) -> LensGroup? { groups.first { $0.id == id } }

    /// Things whose name or search words match the text in a language, best first. Empty text returns everything.
    /// Matching ignores case and diacritics, looks in the language and in English, and puts prefix matches first.
    public func search(_ text: String, language: LensLanguage) -> [LensItem] {
        searchIndex.search(text, language: language).compactMap { itemsByID[$0] }
    }

    /// The verdict for a thing in one household, or the question that has to be answered first.
    /// `answers` maps a question's id to the household's answer.
    public func outcome(for item: LensItem, household: LensHousehold, answers: [String: Bool] = [:]) -> LensOutcome {
        catalog.outcome(for: item, household: household, answers: answers)
    }

    /// The best recogniser that can run here. Check `isUsable`. The first call loads the model (seconds on a first
    /// launch), so call it off the main actor, or use `prepareRecognizer()`. Later calls return the same recogniser.
    public func makeRecognizer() -> any LensRecognizing {
        recognizerLock.lock()
        defer { recognizerLock.unlock() }
        if let loaded = recognizer { return loaded }
        let made = RecognizerChoice.best(for: self)
        recognizer = made
        return made
    }

    /// `makeRecognizer()` on a background task.
    public func prepareRecognizer() async -> any LensRecognizing {
        await Task.detached(priority: .userInitiated) { self.makeRecognizer() }.value
    }

    private var recognizer: (any LensRecognizing)?
    private let recognizerLock = NSLock()

    /// The licences of what the package ships, to show in the app's acknowledgements.
    public var licences: [LensLicence] {
        [("TinyCLIP (Microsoft), the recognition model", "LICENSE-TinyCLIP"), ("OpenAI CLIP, the model TinyCLIP's weights come from", "LICENSE-OpenAI-CLIP")]
            .compactMap { title, file in
                guard let url = Bundle.module.url(forResource: file, withExtension: "txt", subdirectory: "Model"),
                      let text = try? String(contentsOf: url, encoding: .utf8) else { return nil }
                return LensLicence(title: title, text: text)
            }
    }

    /// The best segmenter that can run here. It may always return nil.
    public func makeSegmenter() -> any LensSegmenting {
        #if targetEnvironment(simulator)
        return UnavailableSegmenter()
        #else
        return VisionSegmenter()
        #endif
    }

    /// A tracker that turns frame readings into one steady reading for this household.
    public func makeTracker(household: LensHousehold) -> LensTracker { LensTracker(engine: self, household: household) }

    // MARK: Additions

    /// Every drop-off the catalogue names, for a tray or a settings page.
    public var dropOffs: [LensDropOff] { catalog.file.dropOffs.compactMap { catalog.dropOffs[$0.id] } }

    /// Every source the catalogue cites.
    public var sources: [LensSource] { catalog.file.sources.compactMap { catalog.sources[$0.id] } }

    /// Every source behind one part of a thing's verdict, the shown one first. `LensRule` carries only the first.
    public func sources(for item: LensItem, partID: String, answers: [String: Bool] = [:]) -> [LensSource] {
        (catalog.partRow(itemID: item.id, partID: partID, answers: answers)?.sources ?? []).compactMap { catalog.sources[$0] }
    }

    /// A drop-off offered beside a part's kerbside bin, such as a caps and lids drop-off for a lid that goes in
    /// rubbish. Nil when there is none.
    public func alternativeDropOff(for item: LensItem, partID: String, answers: [String: Bool] = [:]) -> LensDropOff? {
        catalog.partRow(itemID: item.id, partID: partID, answers: answers)?.alternative.flatMap { catalog.dropOffs[$0] }
    }

    /// What a part's bin rests on: a stated rule, the app's own guide, or elimination.
    public func basis(for item: LensItem, partID: String, answers: [String: Bool] = [:]) -> LensBasis {
        LensBasis(rawValue: catalog.partRow(itemID: item.id, partID: partID, answers: answers)?.basis ?? "stated") ?? .stated
    }

    /// Structural faults in the bundled catalogue. Empty in a good build.
    public var catalogueProblems: [String] { catalog.problems }

    /// The date the catalogue's rules were last reviewed against their sources (yyyy-mm-dd).
    public var catalogueReviewed: String { catalog.file.reviewed }

    /// A plain-text report for `-LensSelfTest`: the catalogue's size and health and the recogniser in use.
    public func selfTestReport() -> String {
        let recognizer = makeRecognizer()
        let questionCount = catalog.file.questions.count
        let partCount = catalog.file.items.reduce(0) { $0 + $1.outcome.leaves().reduce(0) { $0 + $1.1.count } }
        var lines = [
            "LENS SELFTEST",
            "catalogue: \(items.count) things, \(groups.count) groups, \(questionCount) questions, \(dropOffs.count) drop-offs, \(sources.count) sources, \(partCount) parts over all answers; reviewed \(catalogueReviewed)",
            "catalogue problems: \(catalogueProblems.isEmpty ? "none" : catalogueProblems.joined(separator: "; "))",
            "recogniser: \(recognizer.modelName), usable here: \(recognizer.isUsable ? "yes" : "no")",
            "embedding model: " + embeddingStatus(),
            "labelled things: \(catalog.file.items.filter { !$0.labels.isEmpty || !$0.broadLabels.isEmpty }.count) of \(items.count) have a stock Vision label"
        ]
        let missing = LensLanguage.allCases.filter { $0 != .en }.map { language in
            "\(language.rawValue) \(catalog.file.text.values.filter { $0[language.rawValue] == nil }.count)"
        }
        lines.append("texts without a translation: " + missing.joined(separator: ", ") + " of \(catalog.file.text.count)")
        lines.append("LENS SELFTEST END")
        return lines.joined(separator: "\n")
    }
}

/// What a verdict's bin rests on.
public enum LensBasis: String, Sendable {
    /// A source states the destination, or it follows from a stated rule.
    case stated
    /// The bin is the one the app's own guide names; the national route is offered as an alternative drop-off.
    case guideAligned = "guide-aligned"
    /// Excluded from recycling by the standard and taken by no other kerbside bin, so rubbish.
    case elimination
    /// No sourced destination: no bin, ask your council. The thing is in the catalogue so recognition can name it.
    case noRule
}

/// A licence the app must show, such as the recognition model's.
public struct LensLicence: Identifiable, Hashable, Sendable {
    public var id: String { title }
    public let title: String
    public let text: String
}

/// Adds up frame readings. Feed it every frame the recogniser reads; it answers `.searching` until
/// the view is steady.
///
/// Votes: each frame adds its guesses' confidences to the things it saw. Frames older than
/// `Thresholds.window` drop out. The view is steady when the last few frames all saw something and the
/// leader kept showing up. Then it answers `.sure` when the leading candidates would all get the same
/// verdict for this household, or one clearly leads; otherwise `.unsure` with the leading candidates.
public struct LensTracker: Sendable {
    let engine: LensEngine
    let household: LensHousehold
    private var frames: [(time: TimeInterval, guesses: [LensGuess])] = []
    private var emptyStreak = 0
    private var signatures: [String: String] = [:]
    /// The running mean a leader (or a group of agreeing candidates) must reach for `.sure`. Defaults to
    /// `Thresholds.sureConfidence`; `lens-eval score --sure` overrides it to print a curve.
    public var sureConfidence: Double = Thresholds.sureConfidence

    init(engine: LensEngine, household: LensHousehold) {
        self.engine = engine
        self.household = household
    }

    public mutating func add(_ frame: LensFrameReading, at seconds: TimeInterval) -> LensReading {
        if let last = frames.last?.time, seconds < last || seconds - last > Thresholds.maxGap { frames.removeAll() }
        guard !frame.nothingInView, !frame.guesses.isEmpty else {
            emptyStreak += 1
            if emptyStreak >= Thresholds.emptyFramesToReset { frames.removeAll() } else { frames.append((seconds, [])) }
            return .searching
        }
        emptyStreak = 0
        frames.append((seconds, Array(frame.guesses.prefix(Thresholds.guessesPerFrame))))
        frames.removeAll { $0.time < seconds - Thresholds.window }

        let recent = frames.suffix(Thresholds.steadyFrames)
        guard recent.count == Thresholds.steadyFrames, recent.allSatisfy({ !$0.guesses.isEmpty }) else { return .searching }

        var votes: [String: Double] = [:]
        var order: [String] = []
        for frame in frames {
            for guess in frame.guesses {
                if votes[guess.item.id] == nil { order.append(guess.item.id) }
                votes[guess.item.id, default: 0] += guess.confidence
            }
        }
        // Most votes first; on a tie, the thing seen first.
        let ranked = order.enumerated().sorted { a, b in
            votes[a.element]! != votes[b.element]! ? votes[a.element]! > votes[b.element]! : a.offset < b.offset
        }.map(\.element)
        guard let leader = ranked.first, let leaderVotes = votes[leader] else { return .searching }
        let presence = recent.filter { $0.guesses.prefix(3).contains { $0.item.id == leader } }.count
        guard presence >= Thresholds.leaderPresence else { return .searching }

        // Running averages: each thing's votes over the frames that saw something (a frame that missed it adds 0).
        let seenFrames = max(1, Double(frames.filter { !$0.guesses.isEmpty }.count))
        let mean = leaderVotes / seenFrames
        let candidates = Array(ranked.prefix { votes[$0]! >= leaderVotes * Thresholds.candidateShare })
        let next = ranked.dropFirst().first.flatMap { votes[$0] } ?? 0
        let clearLead = next == 0 || leaderVotes >= next * Thresholds.clearLeadRatio
        let agree = Set(candidates.map { signature(of: $0) }).count == 1
        let agreeingMean = candidates.reduce(0) { $0 + votes[$1]! } / seenFrames
        if let item = engine.item(id: leader) {
            if mean >= sureConfidence, clearLead || agree { return .sure(item) }
            if agree, agreeingMean >= sureConfidence { return .sure(item) }
        }
        // Not sure yet: keep searching until the same leader has been in view, unbroken, for longer.
        let steadyRun = frames.reversed().prefix { frame in frame.guesses.contains { $0.item.id == leader } }.count
        guard steadyRun >= Thresholds.unsureSteadyFrames else { return .searching }
        let items = ranked.prefix(Thresholds.unsureCandidates).compactMap(engine.item(id:))
        return items.isEmpty ? .searching : .unsure(items)
    }

    public mutating func reset() {
        frames.removeAll()
        emptyStreak = 0
    }

    /// What a thing's verdict looks like in this household, over every answer: equal signatures, equal verdicts.
    private mutating func signature(of itemID: String) -> String {
        if let known = signatures[itemID] { return known }
        guard let item = engine.item(id: itemID) else { return "unknown:\(itemID)" }
        func walk(_ answers: [String: Bool]) -> String {
            switch engine.outcome(for: item, household: household, answers: answers) {
            case .verdict(let verdict):
                return verdict.parts.map { part -> String in
                    switch part.destination {
                    case .bin(let stream): return "\(part.id)>\(stream.rawValue)"
                    case .noBin(let dropOff): return "\(part.id)>off:\(dropOff.id)"
                    }
                }.joined(separator: ",")
            case .question(let question):
                var yes = answers, no = answers
                yes[question.id] = true; no[question.id] = false
                return "\(question.id)?(\(walk(yes)))(\(walk(no)))"
            }
        }
        let value = walk([:])
        signatures[itemID] = value
        return value
    }
}

final class UnavailableRecognizer: LensRecognizing {
    let modelName = "none"
    let isUsable = false
    func read(_ image: CGImage) async throws -> LensFrameReading { LensFrameReading(guesses: [], nothingInView: true) }
}

final class UnavailableSegmenter: LensSegmenting {
    func cutout(in image: CGImage, around unitPoint: CGPoint) async -> LensCutout? { nil }
}

extension LensEngine {
    /// The embedding recogniser's load and known-answer check, and whether its label table matches the catalogue.
    func embeddingStatus() -> String {
        let embedding = makeRecognizer() as? EmbeddingRecognizer ?? EmbeddingRecognizer(engine: self)
        guard let embedding else { return "did not load (model or label table missing, or Core ML refused it)" }
        let ids = embedding.table.index.ids.filter { !$0.hasPrefix("_") }
        let matches = ids == items.map(\.id) && embedding.table.index.promptsSHA256 == LabelTable.promptsHash(catalog)
        return "\(embedding.check); label table \(matches ? "matches" : "DOES NOT match") the catalogue"
    }
}
