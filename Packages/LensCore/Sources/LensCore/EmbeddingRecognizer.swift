import Foundation
import CoreGraphics
import CoreML
import CoreVideo
import CryptoKit
import ImageIO

/// The label table that goes with the image encoder: one unit-length text embedding per catalogue thing, plus
/// "nothing here" rows. Built on the Mac by `Tools/model/embed_labels.py` from each thing's English `prompts`.
struct LabelTable {
    struct Index: Decodable {
        var model: String
        var dim: Int
        var rows: Int
        var ids: [String]
        var nothingRows: [Int]
        var logitScale: Double
        var promptsSHA256: String?
    }
    let index: Index
    /// rows x dim, row-major.
    let values: [Float]

    static func loadBundled() -> LabelTable? {
        guard let jsonURL = Bundle.module.url(forResource: "LensLabels", withExtension: "json", subdirectory: "Model"),
              let tableURL = Bundle.module.url(forResource: "LensLabels", withExtension: "f32", subdirectory: "Model"),
              let json = try? Data(contentsOf: jsonURL), let index = try? JSONDecoder().decode(Index.self, from: json),
              let data = try? Data(contentsOf: tableURL), data.count == index.rows * index.dim * 4,
              index.ids.count == index.rows else { return nil }
        let values = data.withUnsafeBytes { raw in
            (0..<(index.rows * index.dim)).map { Float(bitPattern: UInt32(littleEndian: raw.loadUnaligned(fromByteOffset: $0 * 4, as: UInt32.self))) }
        }
        return LabelTable(index: index, values: values)
    }

    /// The hash `embed_labels.py` writes: every thing's id and English prompts, in catalogue order.
    static func promptsHash(_ catalog: Catalog) -> String {
        let text = catalog.file.items.map { ([$0.id] + $0.prompts).joined(separator: "\t") + "\n" }.joined()
        return SHA256.hash(data: Data(text.utf8)).map { String(format: "%02x", $0) }.joined()
    }

    /// Probabilities over every row: softmax of the logit scale times the cosine (both sides are unit length).
    func probabilities(_ embedding: [Float]) -> [Double] {
        let dim = index.dim
        var logits = [Double](repeating: 0, count: index.rows)
        values.withUnsafeBufferPointer { table in
            for row in 0..<index.rows {
                var dot: Float = 0
                let base = row * dim
                for k in 0..<dim { dot += table[base + k] * embedding[k] }
                logits[row] = index.logitScale * Double(dot)
            }
        }
        let top = logits.max() ?? 0
        let exps = logits.map { exp($0 - top) }
        let sum = exps.reduce(0, +)
        return exps.map { $0 / sum }
    }
}

/// An image-text embedding recogniser: TinyCLIP ViT-40M/32's image encoder (Core ML, 8-bit palettised, bundled
/// compiled in `Model/`) against the label table. The square the ring covers is resized to 224 and embedded;
/// each catalogue thing's probability is a softmax over the table's rows. When a "nothing here" row wins, the
/// frame reads as nothing in view.
///
/// On load it embeds a bundled reference picture and compares the result with the embedding computed on the Mac.
/// In the Simulator, where Core ML is unreliable, it runs on the CPU only and reports itself unusable if the check
/// fails. On a device it runs on the CPU and Neural Engine (the GPU path crashed for some variants on the Mac).
final class EmbeddingRecognizer: LensRecognizing, LensDiagnosing, @unchecked Sendable {
    let modelName: String
    let isUsable: Bool
    /// What the load-time check found, for the self-test.
    let check: String
    let table: LabelTable
    private let model: MLModel
    private let engine: LensEngine
    private let rowItems: [LensItem?]
    private let nothingRows: Set<Int>
    private let lock = NSLock()

    static let side = 224

    static var computeUnits: MLComputeUnits {
        #if targetEnvironment(simulator)
        return .cpuOnly
        #else
        return .cpuAndNeuralEngine
        #endif
    }

    static var computeUnitsName: String { computeUnits == .cpuOnly ? "CPU only" : "CPU and Neural Engine" }

    /// Nil when the model or its table is not in the bundle or will not load.
    init?(engine: LensEngine) {
        guard let url = Bundle.module.url(forResource: "LensImageEncoder", withExtension: "mlmodelc", subdirectory: "Model"),
              let table = LabelTable.loadBundled() else { return nil }
        let configuration = MLModelConfiguration()
        configuration.computeUnits = Self.computeUnits
        guard let model = try? MLModel(contentsOf: url, configuration: configuration) else { return nil }
        self.model = model
        self.table = table
        self.engine = engine
        rowItems = table.index.ids.map { engine.item(id: $0) }
        nothingRows = Set(table.index.nothingRows)
        modelName = "TinyCLIP ViT-40M/32 image encoder, Core ML 8-bit (\(Self.computeUnitsName)), \(table.index.rows) label rows"

        // The known-answer check.
        var cosine = -1.0
        var failure: String?
        if let reference = Self.referencePicture(), let expected = Self.referenceEmbedding() {
            do {
                let embedding = try Self.embed(reference, model: model)
                cosine = Double(zip(embedding, expected).reduce(Float(0)) { $0 + $1.0 * $1.1 })
            } catch { failure = "\(error)" }
        } else { failure = "reference files missing" }
        let passed = failure == nil && cosine >= Thresholds.referenceCosine
        isUsable = passed
        check = failure.map { "reference check failed: \($0)" }
            ?? String(format: "reference cosine %.4f (needs %.2f) on %@: %@", cosine, Thresholds.referenceCosine, Self.computeUnitsName, passed ? "passed" : "FAILED")
    }

    func read(_ image: CGImage) async throws -> LensFrameReading { try diagnose(image).reading }

    func diagnose(_ image: CGImage) throws -> LensDiagnosis {
        let start = Date()
        let embedding: [Float]
        lock.lock()
        defer { lock.unlock() }
        embedding = try Self.embed(image, model: model)
        let modelMs = Date().timeIntervalSince(start) * 1000
        let p = table.probabilities(embedding)
        let order = p.indices.sorted { p[$0] > p[$1] }
        let nothing = order.first.map { nothingRows.contains($0) } ?? true
        var guesses: [LensGuess] = []
        for row in order where !nothingRows.contains(row) && guesses.count < Thresholds.guessesPerFrame {
            guard p[row] >= Thresholds.embeddingMinimumGuess else { break }
            if let item = rowItems[row] { guesses.append(LensGuess(item: item, confidence: p[row])) }
        }
        let labels = order.prefix(12).map { LensLabel(identifier: table.index.ids[$0], confidence: p[$0], precision: 0) }
        return LensDiagnosis(reading: LensFrameReading(guesses: guesses, nothingInView: nothing), labels: labels,
                             classifiedRegion: nil, liftMilliseconds: 0, classifyMilliseconds: modelMs)
    }

    /// The centre square of the image, resized to 224, through the encoder. Returns the unit-length embedding.
    static func embed(_ image: CGImage, model: MLModel) throws -> [Float] {
        let buffer = try pixelBuffer(image)
        let input = try MLDictionaryFeatureProvider(dictionary: ["image": MLFeatureValue(pixelBuffer: buffer)])
        let output = try model.prediction(from: input)
        guard let array = output.featureValue(for: "embedding")?.multiArrayValue else { throw CocoaError(.coderInvalidValue) }
        var values = (0..<array.count).map { Float(truncating: array[$0]) }
        let norm = sqrt(values.reduce(0) { $0 + $1 * $1 })
        if norm > 0 { values = values.map { $0 / norm } }
        return values
    }

    static func pixelBuffer(_ image: CGImage) throws -> CVPixelBuffer {
        var made: CVPixelBuffer?
        let attributes = [kCVPixelBufferCGImageCompatibilityKey: true, kCVPixelBufferCGBitmapContextCompatibilityKey: true] as CFDictionary
        guard CVPixelBufferCreate(nil, side, side, kCVPixelFormatType_32BGRA, attributes, &made) == kCVReturnSuccess, let buffer = made else {
            throw CocoaError(.coderInvalidValue)
        }
        CVPixelBufferLockBaseAddress(buffer, [])
        defer { CVPixelBufferUnlockBaseAddress(buffer, []) }
        guard let context = CGContext(data: CVPixelBufferGetBaseAddress(buffer), width: side, height: side, bitsPerComponent: 8,
                                      bytesPerRow: CVPixelBufferGetBytesPerRow(buffer), space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                      bitmapInfo: CGImageAlphaInfo.noneSkipFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue) else {
            throw CocoaError(.coderInvalidValue)
        }
        // The centre square, as the conversion and the measurements did (crop, then resize).
        let s = min(image.width, image.height)
        let square = image.cropping(to: CGRect(x: (image.width - s) / 2, y: (image.height - s) / 2, width: s, height: s)) ?? image
        context.interpolationQuality = .high
        context.draw(square, in: CGRect(x: 0, y: 0, width: side, height: side))
        return buffer
    }

    static func referencePicture() -> CGImage? {
        guard let url = Bundle.module.url(forResource: "LensReference", withExtension: "png", subdirectory: "Model"),
              let source = CGImageSourceCreateWithURL(url as CFURL, nil) else { return nil }
        return CGImageSourceCreateImageAtIndex(source, 0, nil)
    }

    static func referenceEmbedding() -> [Float]? {
        guard let url = Bundle.module.url(forResource: "LensReference", withExtension: "f32", subdirectory: "Model"),
              let data = try? Data(contentsOf: url), data.count % 4 == 0 else { return nil }
        return data.withUnsafeBytes { raw in
            (0..<(data.count / 4)).map { Float(bitPattern: UInt32(littleEndian: raw.loadUnaligned(fromByteOffset: $0 * 4, as: UInt32.self))) }
        }
    }
}
