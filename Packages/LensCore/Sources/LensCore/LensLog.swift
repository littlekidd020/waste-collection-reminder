import Foundation
import CoreGraphics
import ImageIO
import UniformTypeIdentifiers

/// The things this household has sorted, newest first, kept in one folder on the device:
/// `log.json` and a small PNG per entry. Nothing here leaves the phone. Use from the main actor.
public final class LensLog {
    public static let limit = 30

    public private(set) var entries: [LensLogEntry] = []
    private let directory: URL
    private var indexURL: URL { directory.appendingPathComponent("log.json") }

    public init(directory: URL) {
        self.directory = directory
        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        // the pictures stay on the device: kept out of iCloud and computer backups
        var values = URLResourceValues()
        values.isExcludedFromBackup = true
        var folder = directory
        try? folder.setResourceValues(values)
        if let data = try? Data(contentsOf: indexURL),
           let saved = try? JSONDecoder.lens.decode([LensLogEntry].self, from: data) {
            entries = saved
        }
    }

    /// Records one sorted thing. The cut-out, when there is one, is saved as a small picture.
    @discardableResult
    public func add(itemID: String, stream: LensStream?, cutout: CGImage?, date: Date = Date()) -> LensLogEntry {
        let id = UUID()
        var thumbnailName: String?
        if let cutout, let small = Self.scaled(cutout, longestSide: 240) {
            let name = "\(id.uuidString).png"
            if Self.writePNG(small, to: directory.appendingPathComponent(name)) { thumbnailName = name }
        }
        let entry = LensLogEntry(id: id, itemID: itemID, streamRawValue: stream?.rawValue, date: date, thumbnailName: thumbnailName)
        entries.insert(entry, at: 0)
        for old in entries.dropFirst(Self.limit) { removeThumbnail(of: old) }
        entries = Array(entries.prefix(Self.limit))
        save()
        return entry
    }

    public func thumbnailURL(for entry: LensLogEntry) -> URL? {
        entry.thumbnailName.map { directory.appendingPathComponent($0) }
    }

    /// Removes every entry and every saved picture.
    public func clear() {
        entries.forEach(removeThumbnail)
        entries = []
        try? FileManager.default.removeItem(at: indexURL)
    }

    private func removeThumbnail(of entry: LensLogEntry) {
        if let url = thumbnailURL(for: entry) { try? FileManager.default.removeItem(at: url) }
    }

    private func save() {
        guard let data = try? JSONEncoder.lens.encode(entries) else { return }
        try? data.write(to: indexURL, options: .atomic)
    }

    private static func scaled(_ image: CGImage, longestSide: CGFloat) -> CGImage? {
        let scale = min(1, longestSide / CGFloat(max(image.width, image.height)))
        let width = max(1, Int((CGFloat(image.width) * scale).rounded()))
        let height = max(1, Int((CGFloat(image.height) * scale).rounded()))
        guard let context = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
                                      space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        context.interpolationQuality = .high
        context.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
        return context.makeImage()
    }

    private static func writePNG(_ image: CGImage, to url: URL) -> Bool {
        guard let destination = CGImageDestinationCreateWithURL(url as CFURL, UTType.png.identifier as CFString, 1, nil) else { return false }
        CGImageDestinationAddImage(destination, image, nil)
        return CGImageDestinationFinalize(destination)
    }
}

extension JSONEncoder {
    static var lens: JSONEncoder {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        return encoder
    }
}

extension JSONDecoder {
    static var lens: JSONDecoder {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return decoder
    }
}
