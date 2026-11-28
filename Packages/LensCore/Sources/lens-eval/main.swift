// lens-eval: the engine's self-test and an honest accuracy scorer, on the Mac.
//
//   lens-eval selftest [folder]
//   lens-eval score <folder> [--map file.json] [--sure 0.8] [--curve] [--household rubbish,recycling,glass,foodScraps]
//     --sure overrides the tracker's sure threshold for the run; --curve also prints sure coverage and precision
//     at 0.70, 0.75, 0.80, 0.85 and 0.90.
//   lens-eval sure-rate <folder>     (folders that should never get a confident answer)
//
// `score` reads a folder of sub-folders, each named by a catalogue item id (or mapped to one or more ids by
// --map, a JSON object of folder name to an id or a list of ids), and prints plain tables to paste into a report.
#if os(macOS)
import Foundation
import CoreGraphics
import ImageIO
import LensCore

let engine = LensEngine.shared
let imageExtensions: Set<String> = ["jpg", "jpeg", "png", "heic", "tif", "tiff"]

func loadImage(_ url: URL) -> CGImage? {
    guard let source = CGImageSourceCreateWithURL(url as CFURL, nil) else { return nil }
    // Apply the EXIF orientation, as the app's camera frames arrive upright.
    let options: [CFString: Any] = [kCGImageSourceCreateThumbnailFromImageAlways: true, kCGImageSourceCreateThumbnailWithTransform: true,
                                    kCGImageSourceThumbnailMaxPixelSize: 2048]
    return CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary)
}

func images(in folder: URL) -> [URL] {
    let urls = (try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)) ?? []
    return urls.filter { imageExtensions.contains($0.pathExtension.lowercased()) }.sorted { $0.lastPathComponent < $1.lastPathComponent }
}

/// The viewfinder's square: the centred square of the photo, as the ring covers it.
func centreSquare(_ image: CGImage) -> CGImage {
    let side = min(image.width, image.height)
    return image.cropping(to: CGRect(x: (image.width - side) / 2, y: (image.height - side) / 2, width: side, height: side)) ?? image
}

/// What the tracker settles on when the same frame is held steady for over two seconds.
func steadyReading(_ frame: LensFrameReading, household: LensHousehold, sure: Double? = nil) -> LensReading {
    var tracker = engine.makeTracker(household: household)
    if let sure { tracker.sureConfidence = sure }
    var reading = LensReading.searching
    // Eight readings at three a second: enough for `.sure` (three) and for `.unsure` (six).
    for step in 0..<8 { reading = tracker.add(frame, at: Double(step) / 3) }
    return reading
}

/// Every verdict a thing can get, by answers, as text: "Jar -> glass; Lid -> no bin (Caps and lids drop-off)".
func verdictText(_ item: LensItem, _ household: LensHousehold, _ answers: [String: Bool] = [:]) -> String {
    switch engine.outcome(for: item, household: household, answers: answers) {
    case .verdict(let verdict):
        return verdict.parts.map { part in
            switch part.destination {
            case .bin(let stream): return "\(part.name.en) -> \(stream.rawValue): \"\(part.instruction.en)\""
            case .noBin(let dropOff): return "\(part.name.en) -> no bin (\(dropOff.name.en)): \"\(part.instruction.en)\""
            }
        }.joined(separator: "; ")
    case .question(let question):
        var yes = answers, no = answers
        yes[question.id] = true; no[question.id] = false
        return "asks \"\(question.text.en)\" yes: [\(verdictText(item, household, yes))] no: [\(verdictText(item, household, no))]"
    }
}

/// Destinations only, over every answer: equal text means the same bins.
func binSignature(_ item: LensItem, _ household: LensHousehold, _ answers: [String: Bool] = [:]) -> String {
    switch engine.outcome(for: item, household: household, answers: answers) {
    case .verdict(let verdict):
        return verdict.parts.map { part in
            switch part.destination {
            case .bin(let stream): return "\(part.id):\(stream.rawValue)"
            case .noBin(let dropOff): return "\(part.id):off-\(dropOff.id)"
            }
        }.joined(separator: ",")
    case .question(let question):
        var yes = answers, no = answers
        yes[question.id] = true; no[question.id] = false
        return "\(question.id)?(\(binSignature(item, household, yes)))(\(binSignature(item, household, no)))"
    }
}

func describe(_ reading: LensReading) -> String {
    switch reading {
    case .searching: return "searching"
    case .sure(let item): return "sure: \(item.id)"
    case .unsure(let items): return "unsure: " + items.map(\.id).joined(separator: ", ")
    }
}

func ms(_ value: Double) -> String { String(format: "%.0f ms", value) }

func household(from argument: String?) -> LensHousehold {
    guard let argument else { return LensHousehold(streams: [.rubbish, .recycling, .glass, .foodScraps]) }
    return LensHousehold(streams: Set(argument.split(separator: ",").compactMap { LensStream(rawValue: String($0)) }))
}

func option(_ name: String, in args: [String]) -> String? {
    guard let index = args.firstIndex(of: name), index + 1 < args.count else { return nil }
    return args[index + 1]
}

// MARK: - selftest

func selftest(folder: URL?, household: LensHousehold) async {
    print(engine.selfTestReport())
    let recognizer = engine.makeRecognizer()
    let segmenter = engine.makeSegmenter()
    print("household: \(household.streams.map(\.rawValue).sorted().joined(separator: ", "))")
    guard let folder else { return print("no image folder given") }
    guard let diagnosing = recognizer as? LensDiagnosing else { return print("the recogniser cannot explain itself") }
    for url in images(in: folder) {
        guard let photo = loadImage(url) else { print("\n\(url.lastPathComponent): unreadable"); continue }
        let image = centreSquare(photo)
        print("\n\(url.lastPathComponent) (\(image.width) x \(image.height) square)")
        do {
            let d = try diagnosing.diagnose(image)
            let region = d.classifiedRegion.map { String(format: "crop %.2f %.2f %.2f %.2f", $0.minX, $0.minY, $0.width, $0.height) } ?? "whole square"
            print("  timings: lift \(ms(d.liftMilliseconds)), classify \(ms(d.classifyMilliseconds)); classified \(region)")
            print("  labels: " + d.labels.prefix(6).map { "\($0.identifier) \(String(format: "%.2f", $0.confidence))\($0.precision > 0 ? " p\(Int(($0.precision * 100).rounded()))" : "")" }.joined(separator: ", "))
            let top = d.reading.guesses.prefix(3).map { "\($0.item.id) \(String(format: "%.2f", $0.confidence))" }
            print("  top three: \(top.isEmpty ? "none" : top.joined(separator: ", "))\(d.reading.nothingInView ? " (nothing in view)" : "")")
            let reading = steadyReading(d.reading, household: household)
            print("  reading when held steady: \(describe(reading))")
            if case .sure(let item) = reading { print("  verdict: \(verdictText(item, household))") }
            let start = Date()
            let cut = await segmenter.cutout(in: image, around: CGPoint(x: 0.5, y: 0.5))
            let segMs = Date().timeIntervalSince(start) * 1000
            if let cut {
                print("  cut-out: \(cut.image.width) x \(cut.image.height) px, box \(String(format: "%.2f %.2f %.2f %.2f", cut.box.minX, cut.box.minY, cut.box.width, cut.box.height)), \(cut.outline.count) outline(s) of \(cut.outline.map { String($0.count) }.joined(separator: ", ")) points, \(ms(segMs))")
            } else {
                print("  cut-out: none (\(ms(segMs)))")
            }
        } catch {
            print("  recogniser failed: \(error)")
        }
    }
}

// MARK: - score

struct Row { var truth: String; var file: String; var top: [String]; var frame: LensFrameReading; var reading: LensReading; var binRight: Bool; var topBinRight: Bool; var milliseconds: Double }

func isRight(_ id: String, _ truth: String) -> Bool { truth.split(separator: "|").map(String.init).contains(id) }

/// The tracker's answer for a held frame at a sure threshold, and whether a sure answer has the right bin.
func judge(_ frame: LensFrameReading, truth: String, household: LensHousehold, sure: Double?) -> (LensReading, Bool) {
    let reading = steadyReading(frame, household: household, sure: sure)
    guard case .sure(let item) = reading, let id = truth.split(separator: "|").first, let t = engine.item(id: String(id)) else { return (reading, false) }
    return (reading, binSignature(item, household) == binSignature(t, household))
}

func score(folder: URL, mapURL: URL?, household: LensHousehold, sure: Double?, curve: Bool) {
    var map: [String: [String]] = [:]
    if let mapURL {
        guard let data = try? Data(contentsOf: mapURL), let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            return print("could not read the map \(mapURL.path)")
        }
        for (key, value) in object {
            if let id = value as? String { map[key] = [id] } else if let ids = value as? [String] { map[key] = ids }
        }
    }
    let recognizer = engine.makeRecognizer()
    guard let diagnosing = recognizer as? LensDiagnosing else { return print("the recogniser cannot explain itself") }
    let folders = ((try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: [.isDirectoryKey])) ?? [])
        .filter { (try? $0.resolvingSymlinksInPath().resourceValues(forKeys: [.isDirectoryKey]).isDirectory) == true }
        .sorted { $0.lastPathComponent < $1.lastPathComponent }
    var rows: [Row] = []
    var unknown: [String] = []
    for sub in folders {
        let name = sub.lastPathComponent
        let truths = map[name] ?? [name]
        guard truths.allSatisfy({ engine.item(id: $0) != nil }) else { unknown.append(name); continue }
        for url in images(in: sub) {
            guard let photo = loadImage(url) else { continue }
            let start = Date()
            guard let d = try? diagnosing.diagnose(centreSquare(photo)) else { continue }
            let elapsed = Date().timeIntervalSince(start) * 1000
            let (reading, binRight) = judge(d.reading, truth: truths.joined(separator: "|"), household: household, sure: sure)
            var topBinRight = false
            if let top = d.reading.guesses.first?.item, let truth = engine.item(id: truths[0]) {
                topBinRight = binSignature(top, household) == binSignature(truth, household)
            }
            rows.append(Row(truth: truths.joined(separator: "|"), file: "\(name)/\(url.lastPathComponent)", top: d.reading.guesses.map(\.item.id),
                            frame: d.reading, reading: reading, binRight: binRight, topBinRight: topBinRight, milliseconds: elapsed))
        }
    }
    print("recogniser: \(recognizer.modelName)")
    print("sure threshold: \(String(format: "%.2f", sure ?? engine.makeTracker(household: household).sureConfidence))\(sure == nil ? " (shipping)" : " (override)")")
    print("household: \(household.streams.map(\.rawValue).sorted().joined(separator: ", "))")
    if !unknown.isEmpty { print("skipped folders with no catalogue id: \(unknown.joined(separator: ", "))") }
    guard !rows.isEmpty else { return print("no images scored") }
    func correct(_ row: Row, _ k: Int) -> Bool { row.top.prefix(k).contains { row.truth.split(separator: "|").map(String.init).contains($0) } }
    func pct(_ n: Int, _ d: Int) -> String { d == 0 ? "-" : String(format: "%.0f %%", 100 * Double(n) / Double(d)) }
    let sure = rows.filter { if case .sure = $0.reading { return true } else { return false } }
    let times = rows.map(\.milliseconds).sorted()
    print("")
    print("| measure | value |")
    print("|---|---|")
    print("| images | \(rows.count) in \(Set(rows.map(\.truth)).count) classes |")
    print("| top-1 accuracy | \(pct(rows.filter { correct($0, 1) }.count, rows.count)) |")
    print("| top-3 accuracy | \(pct(rows.filter { correct($0, 3) }.count, rows.count)) |")
    print("| right bin of the top guess, all images | \(pct(rows.filter(\.topBinRight).count, rows.count)) |")
    print("| answered sure | \(pct(sure.count, rows.count)) |")
    print("| abstained (unsure or searching) | \(pct(rows.count - sure.count, rows.count)) |")
    print("| sure and right bin, of all images | \(pct(rows.filter(\.binRight).count, rows.count)) |")
    print("| right thing, of sure answers | \(pct(sure.filter { row in if case .sure(let item) = row.reading { return row.truth.split(separator: "|").map(String.init).contains(item.id) } else { return false } }.count, sure.count)) |")
    print("| right bin, of sure answers | \(pct(sure.filter(\.binRight).count, sure.count)) |")
    print("| wrong bin while sure | \(sure.filter { !$0.binRight }.count) |")
    print("| time per image, median | \(ms(times[times.count / 2])) |")
    print("| time per image, slowest | \(ms(times.last ?? 0)) |")

    print("")
    print("| class | images | top-1 | top-3 | sure | right bin |")
    print("|---|---|---|---|---|---|")
    for truth in Array(Set(rows.map(\.truth))).sorted() {
        let r = rows.filter { $0.truth == truth }
        let s = r.filter { if case .sure = $0.reading { return true } else { return false } }
        print("| \(truth) | \(r.count) | \(pct(r.filter { correct($0, 1) }.count, r.count)) | \(pct(r.filter { correct($0, 3) }.count, r.count)) | \(pct(s.count, r.count)) | \(pct(r.filter(\.binRight).count, r.count)) |")
    }

    print("")
    print("| sure but wrong: file | truth | sure answer (p) | runner-up (p) | bin |")
    print("|---|---|---|---|---|")
    for row in sure {
        guard case .sure(let item) = row.reading, !isRight(item.id, row.truth) || !row.binRight else { continue }
        let p = row.frame.guesses.first { $0.item.id == item.id }?.confidence ?? 0
        let runner = row.frame.guesses.first { $0.item.id != item.id }
        print("| \(row.file) | \(row.truth) | \(item.id) (\(String(format: "%.2f", p))) | \(runner.map { "\($0.item.id) (\(String(format: "%.2f", $0.confidence)))" } ?? "-") | \(row.binRight ? "right" : "WRONG") |")
    }

    if curve {
        print("")
        print("| sure threshold | answered sure | right thing, of sure | right bin, of sure | sure and wrong bin |")
        print("|---|---|---|---|---|")
        for t in [0.70, 0.75, 0.80, 0.85, 0.90] {
            var answered = 0, thing = 0, bin = 0
            for row in rows {
                let (reading, binRight) = judge(row.frame, truth: row.truth, household: household, sure: t)
                guard case .sure(let item) = reading else { continue }
                answered += 1
                if isRight(item.id, row.truth) { thing += 1 }
                if binRight { bin += 1 }
            }
            print("| \(String(format: "%.2f", t)) | \(answered) (\(pct(answered, rows.count))) | \(String(format: "%.1f %%", answered == 0 ? 0 : 100 * Double(thing) / Double(answered))) | \(String(format: "%.1f %%", answered == 0 ? 0 : 100 * Double(bin) / Double(answered))) | \(answered - bin) |")
        }
    }

    var confusions: [String: Int] = [:]
    for row in rows where !correct(row, 1) { confusions["\(row.truth) -> \(row.top.first ?? "nothing")", default: 0] += 1 }
    print("")
    print("| worst confusions (truth -> top guess) | images |")
    print("|---|---|")
    for (pair, count) in confusions.sorted(by: { $0.value != $1.value ? $0.value > $1.value : $0.key < $1.key }).prefix(10) {
        print("| \(pair) | \(count) |")
    }
}

// MARK: - sure-rate

/// For folders of things that should not get a confident answer (empty scenes, objects outside the catalogue):
/// how often each folder produced a sure answer, and what it was.
func sureRate(folder: URL, household: LensHousehold) {
    let recognizer = engine.makeRecognizer()
    guard let diagnosing = recognizer as? LensDiagnosing else { return print("the recogniser cannot explain itself") }
    let folders = ((try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: [.isDirectoryKey])) ?? [])
        .filter { (try? $0.resolvingSymlinksInPath().resourceValues(forKeys: [.isDirectoryKey]).isDirectory) == true }
        .sorted { $0.lastPathComponent < $1.lastPathComponent }
    print("recogniser: \(recognizer.modelName)")
    print("")
    print("| folder | images | sure | sure on a no-rule thing | nothing in view (every frame) | sure answers |")
    print("|---|---|---|---|---|---|")
    var totals = (images: 0, sure: 0, noRule: 0, nothing: 0)
    for sub in folders {
        var count = 0, sure = 0, noRule = 0, nothing = 0
        var answers: [String: Int] = [:]
        for url in images(in: sub) {
            guard let photo = loadImage(url), let d = try? diagnosing.diagnose(centreSquare(photo)) else { continue }
            count += 1
            if d.reading.nothingInView { nothing += 1 }
            if case .sure(let item) = steadyReading(d.reading, household: household) {
                sure += 1
                answers[item.id, default: 0] += 1
                if engine.basis(for: item, partID: "main") == .noRule { noRule += 1 }
            }
        }
        totals = (totals.images + count, totals.sure + sure, totals.noRule + noRule, totals.nothing + nothing)
        let list = answers.sorted { $0.value > $1.value }.map { "\($0.key) \($0.value)" }.joined(separator: ", ")
        print("| \(sub.lastPathComponent) | \(count) | \(sure) | \(noRule) | \(nothing) | \(list) |")
    }
    print("| all | \(totals.images) | \(totals.sure) | \(totals.noRule) | \(totals.nothing) | |")
}

// MARK: - main

let args = Array(CommandLine.arguments.dropFirst())
let home = household(from: option("--household", in: args))
switch args.first {
case "selftest":
    let folder = args.dropFirst().first { !$0.hasPrefix("--") && $0 != option("--household", in: args) }.map { URL(fileURLWithPath: $0) }
    await selftest(folder: folder, household: home)
case "sure-rate":
    guard args.count >= 2 else { print("usage: lens-eval sure-rate <folder>"); exit(2) }
    sureRate(folder: URL(fileURLWithPath: args[1]), household: home)
case "score":
    guard args.count >= 2 else { print("usage: lens-eval score <folder> [--map file.json] [--household a,b,c]"); exit(2) }
    score(folder: URL(fileURLWithPath: args[1]), mapURL: option("--map", in: args).map { URL(fileURLWithPath: $0) }, household: home,
          sure: option("--sure", in: args).flatMap(Double.init), curve: args.contains("--curve"))
default:
    print("usage: lens-eval selftest [folder] | score <folder> [--map file.json] | sure-rate <folder>   [--household a,b,c]")
    exit(2)
}
#else
print("lens-eval runs on the Mac only")
#endif
