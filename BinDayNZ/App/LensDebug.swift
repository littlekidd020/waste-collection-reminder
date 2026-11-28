import CoreGraphics
import Foundation
import ImageIO
import LensCore

/// Launch flags for the Sort tab. Debug builds only; release builds read none of them.
///
/// - `-LensSample jar|mug|phone|scraps|bag`: a bundled still stands in for the camera, so the real
///   pipeline runs in the Simulator.
/// - `-LensFixture <itemID>`: skip recognition and lock onto that catalogue thing over the sample.
/// - `-LensState intro|denied|unavailable|unsure|looking`: force a state for stills (`looking` keeps
///   the ring hunting over the sample: its stand-in recogniser never sees anything).
/// - `-LensSelfTest`: as the app starts, print a device check to the console (load time, a reading
///   and a cut-out of each sample picture, memory); when the Sort tab is built, print what the
///   engine offers this household. Both carry on.
enum LensDebug {
    #if DEBUG
    static var sample: String? { value(after: "-LensSample") ?? fixture.flatMap(sampleName(for:)) ?? (state == "unsure" ? "bag" : state == "looking" ? "jar" : nil) }
    static var fixture: String? { value(after: "-LensFixture") }
    static var state: String? { value(after: "-LensState") }
    static var selfTest: Bool { CommandLine.arguments.contains("-LensSelfTest") }
    /// `-LensOpenList`: open the list sheet on launch, for stills.
    static var openList: Bool { CommandLine.arguments.contains("-LensOpenList") }
    /// Drops the sample's baked cut-out, to show a lock with no outline.
    static var noCutout: Bool { CommandLine.arguments.contains("-LensNoCutout") }
    /// Opens the rule sheet once a fixture locks, for stills.
    static var openRules: Bool { CommandLine.arguments.contains("-LensOpenRules") }
    /// With `-LensOpenList`, opens this thing's page, for stills.
    static var openItem: String? { value(after: "-LensOpenItem") }

    private static func value(after flag: String) -> String? {
        let args = CommandLine.arguments
        guard let index = args.firstIndex(of: flag), index + 1 < args.count, !args[index + 1].hasPrefix("-") else { return nil }
        return args[index + 1]
    }

    /// The sample photograph that shows a fixture thing. Debug fixtures only.
    static func sampleName(for itemID: String) -> String? {
        ["glass-jar": "jar", "ceramic-mug": "mug", "mobile-phone": "phone", "banana-skin": "scraps", "clear-plastic": "bag"][itemID]
    }

    /// Candidates for the forced unsure state. Debug fixtures only.
    static let unsureFixtureIDs = ["clear-plastic", "glass-jar", "ceramic-mug"]

    /// Loads the recogniser, so call it off the main actor.
    nonisolated static func printSelfTest(engine: LensEngine, household: LensHousehold) {
        let recognizer = engine.makeRecognizer()
        var lines = ["LENS UI SELFTEST",
                     "recogniser: \(recognizer.modelName), usable: \(recognizer.isUsable)",
                     "catalogue: \(engine.items.count) things in \(engine.groups.count) groups",
                     "household: \(SortHousehold.ports(household).map(\.rawValue).joined(separator: ", "))"]
        for item in engine.items {
            switch engine.outcome(for: item, household: household) {
            case .verdict(let verdict):
                let parts = verdict.parts.map { part in
                    "\(part.name.en) -> \(part.destination.stream?.rawValue ?? "no bin") (\(part.rule.line.en); \(part.rule.source.title.en))"
                }
                lines.append("  \(item.id): " + parts.joined(separator: " + "))
            case .question(let question):
                lines.append("  \(item.id): asks \"\(question.text.en)\"")
            }
        }
        lines.append("LENS UI SELFTEST END")
        print(lines.joined(separator: "\n"))
        // the engine's own report: catalogue counts and problems, the recogniser, the test set
        print(engine.selfTestReport())
        fflush(stdout)
    }

    /// `-LensSelfTest`: starts the device check as the app starts. It needs no household and no
    /// screen. It reads the saved language code for the report.
    static func startDeviceCheckIfAsked() {
        guard selfTest else { return }
        // at the priority the tab reads frames at, so the timings mean something
        Task.detached(priority: .userInitiated) { await printDeviceCheck(engine: .shared) }
    }

    /// What only a run on a device can tell: how long the recogniser took to be ready, what it makes
    /// of each bundled sample picture and how long a reading takes, whether the real segmenter lifts
    /// a cut-out, and the app's memory with the model loaded. Printed, and saved to
    /// `tmp/lens-device-check.txt` in the app's container.
    nonisolated static func printDeviceCheck(engine: LensEngine) async {
        let clock = ContinuousClock()
        let started = clock.now
        let recognizer = engine.makeRecognizer()
        var lines = ["LENS DEVICE CHECK",
                     "recogniser ready after \(milliseconds(clock.now - started)) ms: \(recognizer.modelName), usable: \(recognizer.isUsable)"]
        let segmenter = engine.makeSegmenter()
        for name in ["jar", "mug", "phone", "scraps", "bag"] {
            guard let picture = LensSamplePicture.load(name) else { lines.append("  \(name): sample picture missing"); continue }
            var times: [Int] = []
            var seen = "read failed"
            for _ in 0..<6 {
                let start = clock.now
                let reading = try? await recognizer.read(picture.frame)
                times.append(milliseconds(clock.now - start))
                guard let reading else { continue }
                seen = reading.nothingInView ? "nothing in view" : reading.guesses.prefix(3)
                    .map { "\($0.item.id) \(String(format: "%.2f", $0.confidence))" }.joined(separator: ", ")
            }
            let start = clock.now
            let cutout = await segmenter.cutout(in: picture.frame, around: CGPoint(x: 0.5, y: 0.5))
            let cutTime = milliseconds(clock.now - start)
            let cut = cutout.map { "cut-out \($0.image.width)x\($0.image.height), \($0.outline.count) outline(s), \($0.outline.map(\.count).reduce(0, +)) points" } ?? "no cut-out"
            lines.append("  \(name) \(picture.frame.width)x\(picture.frame.height): \(seen); readings \(times.map(String.init).joined(separator: " ")) ms; \(cut) in \(cutTime) ms")
        }
        if let footprint = footprintMB() { lines.append(String(format: "memory footprint: %.0f MB", footprint)) }

        let preferredLanguages = Locale.preferredLanguages
        let locale = Locale.current
        let supportedLocalizations = AppLanguage.allCases.map(\.rawValue)
        let matchedLocalizations = Bundle.preferredLocalizations(
            from: supportedLocalizations, forPreferences: preferredLanguages
        )
        let savedLanguage = UserDefaults.standard.string(forKey: "appLanguageCode")
        lines.append("  lang Locale.preferredLanguages: \(preferredLanguages)")
        lines.append("  lang Bundle.main.preferredLocalizations: \(Bundle.main.preferredLocalizations)")
        lines.append("  lang Bundle.main.localizations: \(Bundle.main.localizations)")
        lines.append("  lang Locale.current.identifier: \(locale.identifier)")
        lines.append("  lang Locale.current.region: \(locale.region?.identifier ?? "nil")")
        lines.append("  lang AppLanguage.deviceDefault.rawValue: \(AppLanguage.deviceDefault.rawValue)")
        lines.append("  lang Bundle.preferredLocalizations(from:forPreferences:): \(matchedLocalizations)")
        lines.append("  lang UserDefaults appLanguageCode: \(savedLanguage ?? "nil")")

        let probePreferences: [[String]] = [
            [],
            ["en-NZ"],
            ["en-AU"],
            ["en-GB"],
            ["en"],
            ["en-NZ", "zh-Hant-NZ", "zh-Hans-NZ"],
            ["en-AU", "zh-Hant-AU", "zh-Hans-AU"],
            ["zh-Hant-NZ"],
            ["fr-FR"],
            ["en-NZ", "mi-NZ"],
            ["mi-NZ", "en-NZ"],
        ]
        for preferences in probePreferences {
            let result = Bundle.preferredLocalizations(from: supportedLocalizations, forPreferences: preferences)
            lines.append("  lang probe \(preferences) -> \(result)")
        }
        lines.append("LENS DEVICE CHECK END")
        let text = lines.joined(separator: "\n")
        print(text)
        fflush(stdout)
        try? text.write(to: FileManager.default.temporaryDirectory.appendingPathComponent("lens-device-check.txt"),
                        atomically: true, encoding: .utf8)
    }

    private static func milliseconds(_ duration: Duration) -> Int {
        Int((Double(duration.components.seconds) * 1000 + Double(duration.components.attoseconds) / 1e15).rounded())
    }

    /// The app's memory footprint, the figure iOS limits.
    private static func footprintMB() -> Double? {
        var info = task_vm_info_data_t()
        var count = mach_msg_type_number_t(MemoryLayout<task_vm_info_data_t>.size / MemoryLayout<integer_t>.size)
        let result = withUnsafeMutablePointer(to: &info) { pointer in
            pointer.withMemoryRebound(to: integer_t.self, capacity: Int(count)) {
                task_info(mach_task_self_, task_flavor_t(TASK_VM_INFO), $0, &count)
            }
        }
        return result == KERN_SUCCESS ? Double(info.phys_footprint) / 1_048_576 : nil
    }
    #endif
}

#if DEBUG
/// One of the bundled sample pictures. These are GENERATED pictures (Codex gpt-image-2, made for the
/// round seven prototype) with Vision cut-outs baked on the Mac; they exist only to drive the
/// interface in the Simulator and are excluded from release builds (see `project.yml`).
struct LensSamplePicture {
    let frame: CGImage
    let cutout: LensCutout?

    private struct Manifest: Decodable {
        struct Sample: Decodable {
            let name: String
            let frame: String
            let cutout: String
            let box: [CGFloat]
            let outlines: [[[CGFloat]]]
        }
        let samples: [Sample]
    }

    static func load(_ name: String) -> LensSamplePicture? {
        guard let url = Bundle.main.url(forResource: "lens-samples", withExtension: "json"),
              let data = try? Data(contentsOf: url),
              let manifest = try? JSONDecoder().decode(Manifest.self, from: data),
              let sample = manifest.samples.first(where: { $0.name == name }),
              let frame = image(sample.frame) else { return nil }
        var cutout: LensCutout?
        if let picture = image(sample.cutout), sample.box.count == 4 {
            cutout = LensCutout(image: picture,
                                box: CGRect(x: sample.box[0], y: sample.box[1], width: sample.box[2], height: sample.box[3]),
                                outline: sample.outlines.map { $0.map { CGPoint(x: $0[0], y: $0[1]) } })
        }
        return LensSamplePicture(frame: frame, cutout: cutout)
    }

    private static func image(_ file: String) -> CGImage? {
        guard let url = Bundle.main.url(forResource: (file as NSString).deletingPathExtension, withExtension: (file as NSString).pathExtension),
              let source = CGImageSourceCreateWithURL(url as CFURL, nil) else { return nil }
        return CGImageSourceCreateImageAtIndex(source, 0, nil)
    }
}

/// A still that stands in for the camera: the same picture about three times a second.
@MainActor
final class LensSampleSource: SortFrameSource {
    let picture: LensSamplePicture
    private let gate = FrameGate()
    var onInterruption: ((Bool) -> Void)?
    var onFailure: (() -> Void)?
    var still: CGImage? { picture.frame }
    var hasTorch: Bool { false }
    var torchOn: Bool { false }

    init(picture: LensSamplePicture) { self.picture = picture }

    func frames() -> AsyncStream<CGImage> {
        let frame = picture.frame
        let gate = gate
        return AsyncStream(bufferingPolicy: .bufferingNewest(1)) { continuation in
            let task = Task {
                while !Task.isCancelled {
                    if gate.admit(at: CFAbsoluteTimeGetCurrent()) { continuation.yield(frame) }
                    try? await Task.sleep(for: .milliseconds(50))
                }
                continuation.finish()
            }
            continuation.onTermination = { _ in task.cancel() }
        }
    }

    func lookNow() { gate.open() }
    func setPaused(_ paused: Bool) { gate.setPaused(paused) }
    func setTorch(_ on: Bool) {}
}

/// Hands back the sample's baked cut-out, whatever the frame. Debug only.
final class LensSampleSegmenter: LensSegmenting, @unchecked Sendable {
    private let cutout: LensCutout?
    init(cutout: LensCutout?) { self.cutout = cutout }
    func cutout(in image: CGImage, around unitPoint: CGPoint) async -> LensCutout? { cutout }
}

/// Stands in for the recogniser when a fixture is forced: it is never asked, but it is usable, so
/// the tab does not fall back to the list. Debug only.
final class LensFixtureRecognizer: LensRecognizing, @unchecked Sendable {
    let modelName = "fixture"
    let isUsable = true
    func read(_ image: CGImage) async throws -> LensFrameReading { LensFrameReading(guesses: [], nothingInView: true) }
}
#endif
