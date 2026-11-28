import SwiftUI
import LensCore

/// The Sort tab's own neutrals for text and light over a camera picture. Everything else comes from
/// `Palette` and the lids (`BinType`). Ported from the round seven Lens prototype.
enum Lens {
    /// Warm white: text over the picture.
    static let paper = Color(hex: 0xF7F0E4)
    /// Quieter text over the picture: the thing's name and the rule line.
    static let quiet = Color(hex: 0xF7F0E4, opacity: 0.80)
    /// The light of "no bin", of a question and of a reading the app is unsure about.
    static let pale = Color(hex: 0xF4E8D6)
    /// Deep warm black for scrims and shadows.
    static let night = Color(hex: 0x140D08)
}

extension BinType {
    /// The lid colour as light: outlines, glows, the lamp inside a port. Never a large field.
    var lensLight: Color {
        switch self {
        case .rubbish: return Color(hex: 0xF0805F)
        case .recycling: return Color(hex: 0xF3C262)
        case .glass: return Color(hex: 0x86B2E6)
        case .foodScraps, .organics: return Color(hex: 0x9CD685)
        case .gardenWaste: return Color(hex: 0xC8D27A)
        case .inorganic: return Color(hex: 0xE8B27A)
        }
    }

    /// The bright core of a line of that light.
    var lensCore: Color {
        switch self {
        case .rubbish: return Color(hex: 0xFF9C80)
        case .recycling: return Color(hex: 0xFFD886)
        case .glass: return Color(hex: 0xB4D2FA)
        case .foodScraps, .organics: return Color(hex: 0xBDEEA6)
        case .gardenWaste: return Color(hex: 0xE0E89E)
        case .inorganic: return Color(hex: 0xFFD2A0)
        }
    }
}

extension LensStream {
    /// The app's bin for a stream. Raw values are shared by contract.
    var binType: BinType { BinType(rawValue: rawValue) ?? .rubbish }
}

extension LensDestination {
    var bin: BinType? { stream?.binType }
    var light: Color { bin?.lensLight ?? Lens.pale }
    var core: Color { bin?.lensCore ?? Color(hex: 0xFFFAF2) }
}

extension LensText {
    /// The text in the app's current language.
    var current: String { string(LensLanguage(code: LanguageManager.shared.currentCode)) }
}

extension LensPart {
    /// The bin's name, or "No bin".
    var destinationTitle: String { destination.bin?.displayName ?? L("No bin") }

    /// The headline for this part: "Ask your council" when no official rule says where it goes,
    /// rather than a flat "No bin" the council may not agree with.
    func title(_ item: LensItem, answers: [String: Bool] = [:]) -> String {
        if destination.bin == nil, LensEngine.shared.basis(for: item, partID: id, answers: answers) == .noRule {
            return L("Ask your council")
        }
        return destinationTitle
    }
}

/// A ring, for glass. Thickness is measured inward from the frame.
struct Annulus: Shape {
    var thickness: CGFloat

    var animatableData: CGFloat {
        get { thickness }
        set { thickness = newValue }
    }

    func path(in rect: CGRect) -> Path {
        var path = Path()
        path.addEllipse(in: rect)
        // the inner circle runs the other way round, so the non-zero rule leaves a hole
        let inner = UIBezierPath(ovalIn: rect.insetBy(dx: thickness, dy: thickness)).reversing()
        path.addPath(Path(inner.cgPath))
        return path
    }
}

enum OutlinePath {
    /// A closed Catmull-Rom curve through the points.
    static func path(_ points: [CGPoint]) -> Path {
        var path = Path()
        let n = points.count
        guard n > 3 else { return path }
        path.move(to: points[0])
        for i in 0..<n {
            let p0 = points[(i + n - 1) % n], p1 = points[i], p2 = points[(i + 1) % n], p3 = points[(i + 2) % n]
            let c1 = CGPoint(x: p1.x + (p2.x - p0.x) / 6, y: p1.y + (p2.y - p0.y) / 6)
            let c2 = CGPoint(x: p2.x - (p3.x - p1.x) / 6, y: p2.y - (p3.y - p1.y) / 6)
            path.addCurve(to: p2, control1: c1, control2: c2)
        }
        path.closeSubpath()
        return path
    }
}

/// Closed-form motion from the prototype, for the flights.
enum Motion {
    static func clamp(_ x: Double, _ lo: Double = 0, _ hi: Double = 1) -> Double { min(hi, max(lo, x)) }
    static func smooth(_ x: Double) -> Double { let c = clamp(x); return c * c * (3 - 2 * c) }
    static func lerp(_ a: CGFloat, _ b: CGFloat, _ t: Double) -> CGFloat { a + (b - a) * CGFloat(t) }

    /// A point on a quadratic curve.
    static func bezier(_ a: CGPoint, _ c: CGPoint, _ b: CGPoint, _ t: Double) -> CGPoint {
        let u = 1 - t
        return CGPoint(x: CGFloat(u * u) * a.x + CGFloat(2 * u * t) * c.x + CGFloat(t * t) * b.x,
                       y: CGFloat(u * u) * a.y + CGFloat(2 * u * t) * c.y + CGFloat(t * t) * b.y)
    }

    /// How far along its path a flight is: slow off the bench, gathering speed as it falls.
    static func along(_ u: Double) -> Double { 0.36 * u + 0.64 * u * u }
}

extension View {
    /// The thing's name over the picture: a small tracked uppercase label in quiet white.
    func lensLabel(_ size: CGFloat = 13) -> some View {
        self.kerbFont(size, .semibold, relativeTo: .footnote)
            .textCase(.uppercase)
            .tracking(1.2)
            .foregroundStyle(Lens.quiet)
    }
}
