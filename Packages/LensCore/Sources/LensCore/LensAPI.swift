import Foundation
import CoreGraphics

// The public surface of LensCore. The Sort tab is written against exactly these types.
// Additions are welcome; renaming or removing anything here breaks the app target.

// MARK: - Language and text

/// The app's five languages. Raw values are the app's language codes.
public enum LensLanguage: String, CaseIterable, Codable, Sendable {
    case en
    case zhHans = "zh-Hans"
    case mi
    case ko
    case hi

    /// The language for an app language code; anything unknown reads as English.
    public init(code: String) { self = LensLanguage(rawValue: code) ?? .en }
}

/// A string in the app's languages. The catalogue carries its own translations so that item
/// names and sentences stay beside the rules they belong to.
public struct LensText: Hashable, Codable, Sendable {
    /// Keyed by language code. "en" is always present.
    public var values: [String: String]

    public init(_ values: [String: String]) { self.values = values }
    public init(en: String) { self.values = ["en": en] }

    public init(from decoder: Decoder) throws {
        values = try decoder.singleValueContainer().decode([String: String].self)
    }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.singleValueContainer()
        try container.encode(values)
    }

    public var en: String { values["en"] ?? "" }

    /// The text in a language, falling back to English.
    public func string(_ language: LensLanguage) -> String { values[language.rawValue] ?? en }
}

// MARK: - Where things go

/// A kerbside stream. Raw values match the app's `BinType` raw values.
public enum LensStream: String, CaseIterable, Codable, Sendable {
    case rubbish, recycling, glass, foodScraps, gardenWaste, organics
}

/// A kind of place a thing goes when no kerbside bin takes it.
public struct LensDropOff: Identifiable, Hashable, Sendable {
    public let id: String
    /// Short label for the tray, such as "Battery drop-off".
    public let name: LensText
    /// An official page that says where, when one exists nationally.
    public let link: URL?

    public init(id: String, name: LensText, link: URL? = nil) {
        self.id = id; self.name = name; self.link = link
    }
}

public enum LensDestination: Hashable, Sendable {
    case bin(LensStream)
    case noBin(LensDropOff)

    public var stream: LensStream? { if case .bin(let stream) = self { return stream } else { return nil } }
}

/// Where a rule comes from.
public struct LensSource: Identifiable, Hashable, Sendable {
    public let id: String
    public let title: LensText
    public let url: URL?

    public init(id: String, title: LensText, url: URL? = nil) {
        self.id = id; self.title = title; self.url = url
    }
}

/// The line that decided a verdict, shown under it so nobody has to take the app's word for it.
public struct LensRule: Hashable, Sendable {
    public let line: LensText
    public let source: LensSource

    public init(line: LensText, source: LensSource) { self.line = line; self.source = source }
}

// MARK: - Things

/// A family of things, for sections in the list.
public struct LensGroup: Identifiable, Hashable, Sendable {
    public let id: String
    public let name: LensText

    public init(id: String, name: LensText) { self.id = id; self.name = name }
}

/// One thing the catalogue knows.
public struct LensItem: Identifiable, Hashable, Sendable {
    public let id: String
    public let name: LensText
    public let groupID: String

    public init(id: String, name: LensText, groupID: String) {
        self.id = id; self.name = name; self.groupID = groupID
    }
}

/// One part of a thing and where it goes. A jar has two: the jar and its lid.
public struct LensPart: Identifiable, Hashable, Sendable {
    /// "main" for the thing itself; a short key such as "lid" for a second part.
    public let id: String
    /// The part's name. For a one-part thing this is the item's name.
    public let name: LensText
    public let destination: LensDestination
    /// The one thing to do first, as one short sentence.
    public let instruction: LensText
    public let rule: LensRule

    public init(id: String, name: LensText, destination: LensDestination, instruction: LensText, rule: LensRule) {
        self.id = id; self.name = name; self.destination = destination; self.instruction = instruction; self.rule = rule
    }
}

public struct LensVerdict: Hashable, Sendable {
    public let item: LensItem
    /// Never empty. The first part is the thing itself.
    public let parts: [LensPart]

    public init(item: LensItem, parts: [LensPart]) { self.item = item; self.parts = parts }

    public var isSplit: Bool { parts.count > 1 }
    /// True when the thing itself goes in no kerbside bin.
    public var isNoBin: Bool { parts.first?.destination.stream == nil }
}

/// A yes-or-no question that decides between two verdicts, such as "Does it scrunch into a ball?".
public struct LensQuestion: Identifiable, Hashable, Sendable {
    public let id: String
    public let text: LensText

    public init(id: String, text: LensText) { self.id = id; self.text = text }
}

public enum LensOutcome: Hashable, Sendable {
    case verdict(LensVerdict)
    /// Ask this, then call `outcome` again with the answer recorded under the question's id.
    case question(LensQuestion)
}

/// What the app knows about the household: the kerbside streams it has.
public struct LensHousehold: Hashable, Sendable {
    public var streams: Set<LensStream>

    public init(streams: Set<LensStream>) { self.streams = streams }
}

// MARK: - Recognition

public struct LensGuess: Hashable, Sendable {
    public let item: LensItem
    /// 0...1. Comparable between guesses from one recogniser only.
    public let confidence: Double

    public init(item: LensItem, confidence: Double) { self.item = item; self.confidence = confidence }
}

/// What a recogniser makes of one frame.
public struct LensFrameReading: Sendable {
    /// Best first. Empty when the recogniser has nothing to offer.
    public let guesses: [LensGuess]
    /// The recogniser thinks there is no single thing in view.
    public let nothingInView: Bool

    public init(guesses: [LensGuess], nothingInView: Bool) {
        self.guesses = guesses; self.nothingInView = nothingInView
    }
}

public protocol LensRecognizing: AnyObject, Sendable {
    /// For diagnostics and the self-test.
    var modelName: String { get }
    /// False when no model could be loaded here. The Sort tab then offers the list only.
    var isUsable: Bool { get }
    /// Reads one frame. The image is the square of the view the ring covers. Called a few times a second.
    func read(_ image: CGImage) async throws -> LensFrameReading
}

/// What several frames add up to.
public enum LensReading: Hashable, Sendable {
    /// Nothing steady yet.
    case searching
    /// Steady and confident.
    case sure(LensItem)
    /// Steady, but the leading candidates would not all get the same verdict. Up to three, best first.
    case unsure([LensItem])
}

// MARK: - Cut-outs

/// The thing lifted off its frame.
public struct LensCutout: @unchecked Sendable {
    /// The thing on a transparent ground, cropped to `box`.
    public let image: CGImage
    /// Where the crop sits in the source frame, in unit space with the origin at the top left.
    public let box: CGRect
    /// Closed outlines of the thing in the source frame's unit space, origin at the top left.
    public let outline: [[CGPoint]]

    public init(image: CGImage, box: CGRect, outline: [[CGPoint]]) {
        self.image = image; self.box = box; self.outline = outline
    }
}

public protocol LensSegmenting: AnyObject, Sendable {
    /// Lifts the thing nearest a point (unit space, origin top left). Nil when nothing can be
    /// lifted or lifting is not supported here; the interface must work without a cut-out.
    func cutout(in image: CGImage, around unitPoint: CGPoint) async -> LensCutout?
}

// MARK: - The log of sorted things

public struct LensLogEntry: Identifiable, Hashable, Codable, Sendable {
    public let id: UUID
    public let itemID: String
    /// A stream's raw value, or nil when the thing went to a drop-off.
    public let streamRawValue: String?
    public let date: Date
    /// File name of a small cut-out picture in the log's folder, when one was saved.
    public let thumbnailName: String?

    public init(id: UUID = UUID(), itemID: String, streamRawValue: String?, date: Date, thumbnailName: String?) {
        self.id = id; self.itemID = itemID; self.streamRawValue = streamRawValue; self.date = date; self.thumbnailName = thumbnailName
    }

    public var stream: LensStream? { streamRawValue.flatMap(LensStream.init(rawValue:)) }
}
