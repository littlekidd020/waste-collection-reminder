import Foundation
import CoreLocation

/// Picks a collection schedule from an address, for councils that publish their kerbside collection
/// areas (or a collection day for each road) as open data. The data ships inside the app (built by
/// scripts/build-collection-areas.py) and is matched on the phone: nothing about the address is
/// sent anywhere. The result is a draft the person checks and confirms in the schedule editor.
actor AddressScheduleService {
    static let shared = AddressScheduleService()

    /// A location closer than this to an area's edge may belong to the area next door.
    static let boundaryMargin: Double = 30
    /// How far an address's map location may be from its street, where a council gives a day per road.
    static let roadReach: Double = 150
    /// Older bundled data is not offered; a council may have changed its routes since.
    static let maximumDataAgeInDays = 400

    private let bundle: Bundle
    private var maps: [String: CollectionAreaMap?] = [:]

    init(bundle: Bundle = .main) {
        self.bundle = bundle
    }

    /// A draft schedule for the address at the location, or nil when the council has no bundled
    /// data, the data is out of date, or the address is in none of its areas. Where the council gives
    /// a day per road, the address's street must be one of its roads near the location.
    func proposal(at coordinate: CLLocationCoordinate2D, address: String? = nil, councilID: String, now: Date = Date()) -> AddressScheduleProposal? {
        guard CLLocationCoordinate2DIsValid(coordinate), now.timeIntervalSince1970.isFinite,
              let council = CouncilDirectory.council(id: councilID),
              let map = map(for: councilID), map.isCurrent(at: now) else { return nil }
        return map.proposal(at: coordinate, street: CollectionAreaMap.street(in: address), council: council, now: now)
    }

    private func map(for councilID: String) -> CollectionAreaMap? {
        if let cached = maps[councilID] { return cached }
        let map = Self.url(for: councilID, in: bundle).flatMap { try? CollectionAreaMap(data: Data(contentsOf: $0)) }
        maps[councilID] = .some(map)
        return map
    }

    private static func url(for councilID: String, in bundle: Bundle) -> URL? {
        let name = "collection-areas-" + councilID
        return bundle.url(forResource: name, withExtension: "json")
            ?? bundle.url(forResource: name, withExtension: "json", subdirectory: "CollectionAreas")
    }
}

/// A schedule worked out from council open data for one address, waiting for the person to confirm it.
struct AddressScheduleProposal: Equatable {
    /// Each bin's next regular collection and frequency. Valid as a zone.
    let schedules: [CollectionSchedule]
    let councilName: String
    let source: CollectionAreaMap.Source
    /// The location is within `boundaryMargin` of an area with different days, or just outside every area.
    let nearBoundary: Bool

    /// The draft as a zone, named in the app's current language (read on the main actor).
    var zone: CollectionZone { DataService.shared.manualZone(schedules: schedules) }

    /// Identifies one lookup: a location and the council whose areas it is matched against.
    static func key(for coordinate: CLLocationCoordinate2D?, councilID: String?) -> String? {
        guard let coordinate, let councilID else { return nil }
        return "\(coordinate.latitude),\(coordinate.longitude),\(councilID)"
    }

    /// Whether a zone is this draft, untouched.
    func matches(_ zone: CollectionZone?) -> Bool {
        zone?.schedules == schedules
    }

    /// Shown at the top of the schedule editor.
    var editorIntro: String {
        nearBoundary
            ? L("Your address is near the edge of a collection area, so these dates may not apply to your property. Check them with %@ before confirming.", councilName)
            : L("These dates came from %@ open data for your address. Check them before confirming.", source.publisher)
    }
}

/// One council's collection areas: for each layer (a council may publish one per bin), the areas
/// with their boundaries and collection rules, or the roads with theirs.
struct CollectionAreaMap {
    static let format = 1
    /// Stored coordinates are degrees times this.
    static let unitsPerDegree = 100_000.0

    struct Source: Codable, Hashable {
        let publisher: String
        let datasets: [String]
        let url: URL
        let licence: String
        let licenceURL: URL
        let retrieved: String
    }

    /// How one bin is collected in an area. `anchor` is one regular collection day, yyyy-MM-dd.
    struct Rule: Codable, Hashable {
        let bin: BinType
        let frequency: Frequency
        let anchor: String

        /// The first regular collection on or after `day` (a start of day in the collection calendar).
        func nextDate(onOrAfter day: Date) -> Date? {
            guard let anchorDay = CollectionAreaMap.day(anchor) else { return nil }
            let calendar = ScheduleEngine.collectionCalendar
            let interval = frequency.intervalDays
            guard let elapsed = calendar.dateComponents([.day], from: anchorDay, to: day).day else { return nil }
            let sinceLast = ((elapsed % interval) + interval) % interval
            return calendar.date(byAdding: .day, value: (interval - sinceLast) % interval, to: day)
        }
    }

    struct Area {
        let id: String
        let rules: Set<Rule>
        /// Bounding box and rings in stored units: x is longitude, y latitude.
        let minimum: SIMD2<Double>
        let maximum: SIMD2<Double>
        let rings: [[SIMD2<Double>]]

        /// Even-odd over every ring, so holes and multi-part areas need no grouping.
        func contains(_ point: SIMD2<Double>) -> Bool {
            guard point.x >= minimum.x, point.x <= maximum.x, point.y >= minimum.y, point.y <= maximum.y else { return false }
            var inside = false
            for ring in rings {
                var previous = ring[ring.count - 1]
                for current in ring {
                    if (current.y > point.y) != (previous.y > point.y),
                       point.x < (previous.x - current.x) * (point.y - current.y) / (previous.y - current.y) + current.x {
                        inside.toggle()
                    }
                    previous = current
                }
            }
            return inside
        }

        /// Metres from the point to the nearest edge. `metresPerUnit` converts stored units near the point.
        func distanceToEdge(from point: SIMD2<Double>, metresPerUnit: SIMD2<Double>) -> Double {
            CollectionAreaMap.distance(from: point, to: rings, metresPerUnit: metresPerUnit)
        }

        func isNear(_ point: SIMD2<Double>, within margin: SIMD2<Double>) -> Bool {
            CollectionAreaMap.box(minimum, maximum, holds: point, within: margin)
        }
    }

    /// Stretches of one road collected on the same days, for councils that give a day per road. A
    /// road whose day changes partway along has one of these for each day.
    struct Road {
        let id: String
        /// The council's name for the road, as a `roadKey`.
        let key: String
        let rules: Set<Rule>
        /// Bounding box and lines in stored units: x is longitude, y latitude.
        let minimum: SIMD2<Double>
        let maximum: SIMD2<Double>
        let lines: [[SIMD2<Double>]]

        /// Metres from the point to the nearest stretch.
        func distance(from point: SIMD2<Double>, metresPerUnit: SIMD2<Double>) -> Double {
            CollectionAreaMap.distance(from: point, to: lines, metresPerUnit: metresPerUnit)
        }

        func isNear(_ point: SIMD2<Double>, within margin: SIMD2<Double>) -> Bool {
            CollectionAreaMap.box(minimum, maximum, holds: point, within: margin)
        }
    }

    /// A layer holds areas or, for a council that gives a day per road, roads.
    struct Layer {
        let name: String
        let areas: [Area]
        let roads: [Road]

        init(name: String, areas: [Area] = [], roads: [Road] = []) {
            self.name = name
            self.areas = areas
            self.roads = roads
        }
    }

    let councilID: String
    let source: Source
    /// The last day of the council calendars the fortnights were read from, when the data itself
    /// doesn't date them. No dates are offered after it.
    let validUntil: Date?
    let layers: [Layer]

    init(data: Data) throws {
        let file = try JSONDecoder().decode(File.self, from: data)
        guard file.format == Self.format, Self.day(file.source.retrieved) != nil else { throw CollectionAreaError.unsupported }
        councilID = file.councilId
        source = file.source
        if let text = file.validUntil {
            guard let day = Self.day(text) else { throw CollectionAreaError.unsupported }
            validUntil = day
        } else {
            validUntil = nil
        }
        layers = file.layers.map { layer in
            Layer(name: layer.name, areas: (layer.areas ?? []).compactMap(Self.area), roads: (layer.roads ?? []).compactMap(Self.road))
        }
    }

    /// Whether the bundled data is recent enough to offer, and within the calendars it was checked against.
    func isCurrent(at now: Date) -> Bool {
        let calendar = ScheduleEngine.collectionCalendar
        guard let retrieved = Self.day(source.retrieved),
              let limit = calendar.date(byAdding: .day, value: AddressScheduleService.maximumDataAgeInDays, to: retrieved),
              now < limit else { return false }
        guard let validUntil else { return true }
        guard let end = calendar.date(byAdding: .day, value: 1, to: validUntil) else { return false }
        return now < end
    }

    /// `street` is the address's street name, needed where the council gives a day per road.
    func proposal(at coordinate: CLLocationCoordinate2D, street: String? = nil, council: Council, now: Date) -> AddressScheduleProposal? {
        let point = SIMD2(coordinate.longitude, coordinate.latitude) * Self.unitsPerDegree
        let metresPerDegree = SIMD2(111_320 * cos(coordinate.latitude * .pi / 180), 110_540.0)
        let metresPerUnit = metresPerDegree / Self.unitsPerDegree
        var rules: [BinType: Rule] = [:]
        var conflicting = Set<BinType>()
        var nearBoundary = false
        for layer in layers {
            let found = layer.roads.isEmpty
                ? Self.match(point, in: layer, metresPerUnit: metresPerUnit).map { (rules: $0.area.rules, uncertain: $0.uncertain) }
                : Self.matchRoad(point, street: street, in: layer, metresPerUnit: metresPerUnit)
            guard let match = found else { continue }
            nearBoundary = nearBoundary || match.uncertain
            for rule in match.rules {
                if let existing = rules[rule.bin], existing != rule { conflicting.insert(rule.bin) }
                rules[rule.bin] = rule
            }
        }
        let calendar = ScheduleEngine.collectionCalendar
        let today = calendar.startOfDay(for: now)
        let schedules = BinType.allCases.compactMap { bin -> CollectionSchedule? in
            guard bin != .inorganic, !conflicting.contains(bin), let rule = rules[bin],
                  let next = rule.nextDate(onOrAfter: today) else { return nil }
            return CollectionSchedule(id: bin.rawValue, binType: bin, frequency: rule.frequency, anchorDate: next)
        }
        // A date past the end of the calendar the cycle was read from isn't one the data vouches for,
        // so a draft that would need one isn't offered.
        if let validUntil, schedules.contains(where: { $0.anchorDate > validUntil }) { return nil }
        // Validity does not depend on the zone's name, so the localised name is left to the caller.
        guard CollectionZone(id: DataService.manualZoneID, name: "", suburbs: [], schedules: schedules).isValid else { return nil }
        return AddressScheduleProposal(schedules: schedules, councilName: council.name, source: source, nearBoundary: nearBoundary)
    }

    /// The area a point belongs to in one layer: the one it sits deepest inside, or failing that the
    /// nearest within the margin. Uncertain when outside every area, or when another area close by
    /// (or overlapping) collects on different days.
    static func match(_ point: SIMD2<Double>, in layer: Layer, metresPerUnit: SIMD2<Double>) -> (area: Area, uncertain: Bool)? {
        let margin = AddressScheduleService.boundaryMargin
        let marginUnits = SIMD2(repeating: margin) / metresPerUnit
        var candidates: [(area: Area, inside: Bool, distance: Double)] = []
        for area in layer.areas where area.isNear(point, within: marginUnits) {
            let inside = area.contains(point)
            let distance = area.distanceToEdge(from: point, metresPerUnit: metresPerUnit)
            if inside || distance <= margin { candidates.append((area, inside, distance)) }
        }
        let insideCandidates = candidates.filter(\.inside)
        guard let chosen = insideCandidates.max(by: { $0.distance < $1.distance })
                ?? candidates.min(by: { $0.distance < $1.distance }) else { return nil }
        let disagreement = candidates.contains { $0.area.id != chosen.area.id && $0.area.rules != chosen.area.rules }
        return (chosen.area, !chosen.inside || disagreement)
    }

    /// The rules of the road an address is on, in a layer of roads: the nearest stretch of the
    /// address's own street within `roadReach`. A nearer road of another name doesn't count, as a
    /// corner property is collected on the street it is addressed to. Uncertain when a stretch of the
    /// same street with other days is nearly as close: the day changes partway along it there.
    /// Nothing without a street, or when the data has no road of that name near the location.
    static func matchRoad(_ point: SIMD2<Double>, street: String?, in layer: Layer, metresPerUnit: SIMD2<Double>) -> (rules: Set<Rule>, uncertain: Bool)? {
        guard let street else { return nil }
        let key = roadKey(street)
        let reach = AddressScheduleService.roadReach
        let reachUnits = SIMD2(repeating: reach) / metresPerUnit
        var candidates: [(road: Road, distance: Double)] = []
        for road in layer.roads where road.key == key && road.isNear(point, within: reachUnits) {
            let distance = road.distance(from: point, metresPerUnit: metresPerUnit)
            if distance <= reach { candidates.append((road, distance)) }
        }
        guard let chosen = candidates.min(by: { $0.distance < $1.distance }) else { return nil }
        let margin = AddressScheduleService.boundaryMargin
        let disagreement = candidates.contains { $0.road.rules != chosen.road.rules && $0.distance <= chosen.distance + margin }
        return (chosen.road.rules, disagreement)
    }

    /// The street in an address as the app writes it ("12A Gore St, Bluff"): the words of its first
    /// part after the house number. Nil without an address, or when the first part has only a number.
    static func street(in address: String?) -> String? {
        guard let first = address?.split(separator: ",").first else { return nil }
        let words = first.split(separator: " ").drop { $0.contains(where: \.isNumber) }
        return words.isEmpty ? nil : words.joined(separator: " ")
    }

    /// A road name in a form where the council's spelling and an address's agree: capitals without
    /// accents or punctuation, with the road type and a direction after it written out. "Te Hāpara
    /// Cres" and "TE HAPARA CRESCENT" give the same key, as do "Gladstone Rd S" and "Gladstone Road South".
    static func roadKey(_ name: String) -> String {
        let folded = name.folding(options: .diacriticInsensitive, locale: nil).uppercased()
            .replacingOccurrences(of: "'", with: "").replacingOccurrences(of: "\u{2019}", with: "")
        var words = folded.split { !$0.isLetter && !$0.isNumber }.map(String.init)
        guard words.count >= 2 else { return words.joined(separator: " ") }
        var typeIndex = words.count - 1
        let last = words[typeIndex]
        if words.count >= 3, let direction = directions[last] ?? (directions.values.contains(last) ? last : nil),
           roadTypes[words[typeIndex - 1]] != nil || roadTypeNames.contains(words[typeIndex - 1]) {
            words[typeIndex] = direction
            typeIndex -= 1
        }
        if let type = roadTypes[words[typeIndex]] { words[typeIndex] = type }
        return words.joined(separator: " ")
    }

    private static let roadTypeNames = Set(roadTypes.values)
    /// Road type abbreviations used in New Zealand addresses.
    private static let roadTypes = [
        "AV": "AVENUE", "AVE": "AVENUE", "BLVD": "BOULEVARD", "CCT": "CIRCUIT", "CL": "CLOSE", "CR": "CRESCENT",
        "CRES": "CRESCENT", "CRT": "COURT", "CT": "COURT", "DR": "DRIVE", "ESP": "ESPLANADE", "GDNS": "GARDENS",
        "GLN": "GLEN", "GR": "GROVE", "GRN": "GREEN", "GRV": "GROVE", "HTS": "HEIGHTS", "HWY": "HIGHWAY",
        "LN": "LANE", "MWY": "MOTORWAY", "PDE": "PARADE", "PK": "PARK", "PKWY": "PARKWAY", "PL": "PLACE",
        "PROM": "PROMENADE", "QY": "QUAY", "RD": "ROAD", "RDG": "RIDGE", "SQ": "SQUARE", "ST": "STREET",
        "TCE": "TERRACE", "TRK": "TRACK", "VW": "VIEW", "WY": "WAY",
    ]
    private static let directions = ["N": "NORTH", "S": "SOUTH", "E": "EAST", "W": "WEST"]

    /// Metres from the point to the nearest point on any of the lines; a ring is a closed line.
    static func distance(from point: SIMD2<Double>, to lines: [[SIMD2<Double>]], metresPerUnit: SIMD2<Double>) -> Double {
        var best = Double.infinity
        for line in lines {
            guard let first = line.first else { continue }
            var previous = (first - point) * metresPerUnit
            for vertex in line.dropFirst() {
                let current = (vertex - point) * metresPerUnit
                let edge = current - previous
                let lengthSquared = (edge * edge).sum()
                let t = lengthSquared > 0 ? min(1, max(0, -(previous * edge).sum() / lengthSquared)) : 0
                let nearest = previous + edge * t
                best = min(best, (nearest * nearest).sum().squareRoot())
                previous = current
            }
        }
        return best
    }

    /// Whether the box, grown by `margin` on every side, holds the point.
    static func box(_ minimum: SIMD2<Double>, _ maximum: SIMD2<Double>, holds point: SIMD2<Double>, within margin: SIMD2<Double>) -> Bool {
        point.x >= minimum.x - margin.x && point.x <= maximum.x + margin.x
            && point.y >= minimum.y - margin.y && point.y <= maximum.y + margin.y
    }

    /// A yyyy-MM-dd day in the collection calendar.
    static func day(_ text: String) -> Date? {
        let parts = text.split(separator: "-").compactMap { Int($0) }
        guard parts.count == 3 else { return nil }
        let calendar = ScheduleEngine.collectionCalendar
        guard let date = calendar.date(from: DateComponents(year: parts[0], month: parts[1], day: parts[2])) else { return nil }
        let check = calendar.dateComponents([.year, .month, .day], from: date)
        return check.year == parts[0] && check.month == parts[1] && check.day == parts[2] ? date : nil
    }

    /// An area with no rules is one the data cannot schedule (a depot, inner-city daily collection,
    /// outside the collection area): a location in it gets no dates from that layer.
    private static func area(_ record: File.AreaRecord) -> Area? {
        guard record.bbox.count == 4 else { return nil }
        let rings = record.rings.compactMap { points($0, atLeast: 4) }
        guard !rings.isEmpty else { return nil }
        return Area(id: record.id, rules: Set(record.rules),
                    minimum: SIMD2(Double(record.bbox[0]), Double(record.bbox[1])),
                    maximum: SIMD2(Double(record.bbox[2]), Double(record.bbox[3])), rings: rings)
    }

    private static func road(_ record: File.RoadRecord) -> Road? {
        let key = roadKey(record.road)
        guard record.bbox.count == 4, !key.isEmpty else { return nil }
        let lines = record.lines.compactMap { points($0, atLeast: 2) }
        guard !lines.isEmpty else { return nil }
        return Road(id: record.id, key: key, rules: Set(record.rules),
                    minimum: SIMD2(Double(record.bbox[0]), Double(record.bbox[1])),
                    maximum: SIMD2(Double(record.bbox[2]), Double(record.bbox[3])), lines: lines)
    }

    /// Points from a delta-encoded [x0, y0, dx, dy, ...] list, when it has at least `count` of them.
    private static func points(_ flat: [Int], atLeast count: Int) -> [SIMD2<Double>]? {
        guard flat.count >= 2 * count, flat.count.isMultiple(of: 2) else { return nil }
        var points: [SIMD2<Double>] = []
        points.reserveCapacity(flat.count / 2)
        var x = 0, y = 0
        for index in stride(from: 0, to: flat.count, by: 2) {
            x += flat[index]
            y += flat[index + 1]
            points.append(SIMD2(Double(x), Double(y)))
        }
        return points
    }

    private struct File: Decodable {
        struct AreaRecord: Decodable {
            let id: String
            let rules: [Rule]
            let bbox: [Int]
            let rings: [[Int]]
        }
        /// The council's road name, as it publishes it, and the road's stretches as delta-encoded lines.
        struct RoadRecord: Decodable {
            let id: String
            let road: String
            let rules: [Rule]
            let bbox: [Int]
            let lines: [[Int]]
        }
        struct LayerRecord: Decodable {
            let name: String
            let areas: [AreaRecord]?
            let roads: [RoadRecord]?
        }
        let format: Int
        let councilId: String
        let source: Source
        let validUntil: String?
        let layers: [LayerRecord]
    }
}

enum CollectionAreaError: Error {
    case unsupported
}

/// The bundled open data sources, for the Acknowledgements page, from the small manifest the build
/// script writes beside the area files.
enum CollectionAreaSources {
    static let all: [CollectionAreaMap.Source] = {
        let name = "collection-area-sources"
        guard let url = Bundle.main.url(forResource: name, withExtension: "json")
                ?? Bundle.main.url(forResource: name, withExtension: "json", subdirectory: "CollectionAreas"),
              let data = try? Data(contentsOf: url),
              let sources = try? JSONDecoder().decode([CollectionAreaMap.Source].self, from: data) else { return [] }
        return sources
    }()
}
