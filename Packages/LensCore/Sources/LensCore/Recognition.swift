import Foundation
import CoreGraphics
import Vision

// MARK: - Choosing a recogniser

/// The recognisers this package knows, best first: the embedding recogniser when its model loads and passes its
/// known-answer check, then the stock classifier (unusable in the Simulator), then whatever loaded, unusable.
enum RecognizerChoice {
    static var candidates: [(LensEngine) -> (any LensRecognizing)?] {
        [
            { EmbeddingRecognizer(engine: $0) },
            { StockRecognizer(engine: $0) }
        ]
    }

    static func best(for engine: LensEngine) -> any LensRecognizing {
        let loaded = candidates.compactMap { $0(engine) }
        return loaded.first { $0.isUsable } ?? loaded.first ?? UnavailableRecognizer()
    }
}

// MARK: - Diagnostics, for the self-test and `lens-eval`

/// One label a recogniser saw, with the highest of Vision's precision points it met (0 for none).
public struct LensLabel: Hashable, Sendable {
    public let identifier: String
    public let confidence: Double
    public let precision: Double
}

/// Everything a recogniser did with one image.
public struct LensDiagnosis: Sendable {
    public let reading: LensFrameReading
    /// The labels the classifier returned, best first, before mapping to things.
    public let labels: [LensLabel]
    /// The square the classifier read, in unit space of the input image (origin top left); nil for the whole image.
    public let classifiedRegion: CGRect?
    public let liftMilliseconds: Double
    public let classifyMilliseconds: Double
}

/// A recogniser that can explain itself. Every recogniser in this package conforms.
public protocol LensDiagnosing {
    func diagnose(_ image: CGImage) throws -> LensDiagnosis
}

// MARK: - The stock recogniser

/// Apple's stock classifier (`VNClassifyImageRequest`), mapped to catalogue things through the catalogue's label
/// lists. It is weak: Vision's 1,303 labels have no battery, no soft plastic, no tin, no meat tray. It lifts the
/// foreground thing first and classifies the crop around it, because on the whole frame it describes the room.
final class StockRecognizer: LensRecognizing, LensDiagnosing, @unchecked Sendable {
    private let engine: LensEngine
    let modelName: String

    init(engine: LensEngine) {
        self.engine = engine
        modelName = "Vision VNClassifyImageRequest (revision \(VNClassifyImageRequest().revision)), stock labels"
    }

    /// Vision's classifier fails on the Simulator's GPU and returns nonsense on its CPU (round-seven prototype).
    var isUsable: Bool {
        #if targetEnvironment(simulator)
        return false
        #else
        return true
        #endif
    }

    func read(_ image: CGImage) async throws -> LensFrameReading { try diagnose(image).reading }

    func diagnose(_ image: CGImage) throws -> LensDiagnosis {
        let liftStart = Date()
        let subject = Self.subjectBox(in: image)
        let liftMs = Date().timeIntervalSince(liftStart) * 1000

        var region: CGRect?
        var target = image
        if let subject {
            let pad = max(subject.width, subject.height) * Thresholds.cropPadding
            let crop = subject.insetBy(dx: -pad, dy: -pad).integral
                .intersection(CGRect(x: 0, y: 0, width: image.width, height: image.height))
            if crop.width >= 32, crop.height >= 32, let cropped = image.cropping(to: crop) {
                target = cropped
                region = CGRect(x: crop.minX / CGFloat(image.width), y: crop.minY / CGFloat(image.height),
                                width: crop.width / CGFloat(image.width), height: crop.height / CGFloat(image.height))
            }
        }

        let classifyStart = Date()
        let request = VNClassifyImageRequest()
        try VNImageRequestHandler(cgImage: target, options: [:]).perform([request])
        let classifyMs = Date().timeIntervalSince(classifyStart) * 1000
        let observations = (request.results ?? []).sorted { $0.confidence > $1.confidence }

        var labels: [LensLabel] = []
        var scores: [String: Double] = [:]
        for observation in observations.prefix(40) {
            let point = Thresholds.precisionPoints.first { observation.hasMinimumRecall(0, forPrecision: $0) } ?? 0
            if labels.count < 12 {
                labels.append(LensLabel(identifier: observation.identifier, confidence: Double(observation.confidence), precision: Double(point)))
            }
            guard point >= Thresholds.speakPrecision, let things = engine.catalog.labelIndex[observation.identifier] else { continue }
            let precisionWeight = point >= Thresholds.surePrecision ? 1 : Thresholds.weakPrecisionWeight
            for thing in things {
                let score = Double(observation.confidence) * thing.weight * precisionWeight
                scores[thing.itemID] = max(scores[thing.itemID] ?? 0, score)
            }
        }
        let guesses = scores.filter { $0.value >= Thresholds.minimumGuess }.sorted { $0.value != $1.value ? $0.value > $1.value : $0.key < $1.key }
            .prefix(Thresholds.guessesPerFrame)
            .compactMap { entry in engine.item(id: entry.key).map { LensGuess(item: $0, confidence: min(1, entry.value)) } }
        // Nothing lifted off the background and nothing named: there is no single thing in view.
        let reading = LensFrameReading(guesses: guesses, nothingInView: subject == nil && guesses.isEmpty)
        return LensDiagnosis(reading: reading, labels: labels, classifiedRegion: region, liftMilliseconds: liftMs, classifyMilliseconds: classifyMs)
    }

    /// The box around every foreground instance, in pixels, origin top left; nil when nothing lifts.
    static func subjectBox(in image: CGImage) -> CGRect? {
        let request = VNGenerateForegroundInstanceMaskRequest()
        let handler = VNImageRequestHandler(cgImage: image, options: [:])
        guard (try? handler.perform([request])) != nil, let observation = request.results?.first,
              !observation.allInstances.isEmpty else { return nil }
        let buffer = observation.instanceMask
        CVPixelBufferLockBaseAddress(buffer, .readOnly)
        defer { CVPixelBufferUnlockBaseAddress(buffer, .readOnly) }
        guard let base = CVPixelBufferGetBaseAddress(buffer) else { return nil }
        let w = CVPixelBufferGetWidth(buffer), h = CVPixelBufferGetHeight(buffer), rowBytes = CVPixelBufferGetBytesPerRow(buffer)
        var x0 = w, y0 = h, x1 = -1, y1 = -1
        for y in 0..<h {
            let row = base.advanced(by: y * rowBytes).assumingMemoryBound(to: UInt8.self)
            for x in 0..<w where row[x] != 0 { x0 = min(x0, x); x1 = max(x1, x); y0 = min(y0, y); y1 = max(y1, y) }
        }
        guard x1 >= x0, y1 >= y0 else { return nil }
        let sx = CGFloat(image.width) / CGFloat(w), sy = CGFloat(image.height) / CGFloat(h)
        return CGRect(x: CGFloat(x0) * sx, y: CGFloat(y0) * sy, width: CGFloat(x1 - x0 + 1) * sx, height: CGFloat(y1 - y0 + 1) * sy)
    }
}
