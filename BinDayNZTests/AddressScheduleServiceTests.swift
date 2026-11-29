import XCTest
import CoreLocation
@testable import BinDayNZ

final class AddressScheduleServiceTests: XCTestCase {
    private typealias Rule = CollectionAreaMap.Rule

    private let christchurch = "christchurch-city-council"
    private let palmerstonNorth = "palmerston-north-city-council"
    private let marlborough = "marlborough-district-council"
    private let waimakariri = "waimakariri-district-council"
    private let gisborne = "gisborne-district-council"
    /// Every council with bundled collection areas.
    private let bundledCouncils: Set<String> = [
        "christchurch-city-council", "palmerston-north-city-council", "marlborough-district-council",
        "taupo-district-council", "waimakariri-district-council", "invercargill-city-council",
        "southland-district-council", "gore-district-council", "masterton-district-council",
        "carterton-district-council", "south-wairarapa-district-council", "new-plymouth-district-council",
        "gisborne-district-council",
    ]

    // MARK: - Dates

    func testRuleNextDateStaysOnItsCycle() {
        let recycling = Rule(bin: .recycling, frequency: .fortnightly, anchor: "2026-12-11")
        XCTAssertEqual(recycling.nextDate(onOrAfter: day(2026, 11, 28)), day(2026, 12, 11))
        XCTAssertEqual(recycling.nextDate(onOrAfter: day(2026, 12, 11)), day(2026, 12, 11))
        XCTAssertEqual(recycling.nextDate(onOrAfter: day(2026, 12, 12)), day(2026, 12, 25))
        // Before the anchor the cycle runs backwards too, and it holds across the April clock change.
        XCTAssertEqual(recycling.nextDate(onOrAfter: day(2026, 11, 27)), day(2026, 11, 27))
        XCTAssertEqual(recycling.nextDate(onOrAfter: day(2027, 4, 4)), day(2027, 4, 16))

        let organics = Rule(bin: .organics, frequency: .weekly, anchor: "2026-12-04")
        XCTAssertEqual(organics.nextDate(onOrAfter: day(2026, 11, 28)), day(2026, 12, 4))
        XCTAssertEqual(organics.nextDate(onOrAfter: day(2026, 12, 5)), day(2026, 12, 11))
    }

    func testDayParsingRejectsImpossibleDates() {
        XCTAssertEqual(CollectionAreaMap.day("2026-12-04"), day(2026, 12, 4))
        XCTAssertNil(CollectionAreaMap.day("2026-02-30"))
        XCTAssertNil(CollectionAreaMap.day("4 December 2026"))
        XCTAssertNil(Rule(bin: .rubbish, frequency: .weekly, anchor: "soon").nextDate(onOrAfter: day(2026, 11, 28)))
    }

    // MARK: - Matching (in metres, one stored unit per metre)

    private let weeklyFriday: Set<Rule> = [Rule(bin: .rubbish, frequency: .weekly, anchor: "2026-12-04")]
    private let weeklyTuesday: Set<Rule> = [Rule(bin: .rubbish, frequency: .weekly, anchor: "2026-12-01")]

    private var layer: CollectionAreaMap.Layer {
        let hole = ring(400, 400, 600, 600)
        return CollectionAreaMap.Layer(name: "test", areas: [
            area("a", 0, 0, 1000, 1000, rules: weeklyFriday, holes: [hole]),
            area("b", 1000, 0, 2000, 1000, rules: weeklyTuesday),
            area("c", 0, 1000, 1000, 2000, rules: weeklyFriday),
        ])
    }

    func testAPointWellInsideAnAreaIsCertain() throws {
        let match = try XCTUnwrap(match(200, 200))
        XCTAssertEqual(match.area.id, "a")
        XCTAssertFalse(match.uncertain)
    }

    func testAHoleIsNotPartOfTheArea() {
        XCTAssertNil(match(500, 500))
    }

    func testNearAnAreaWithOtherDaysIsUncertain() throws {
        let match = try XCTUnwrap(match(990, 500))
        XCTAssertEqual(match.area.id, "a")
        XCTAssertTrue(match.uncertain)
    }

    func testNearAnAreaWithTheSameDaysIsCertain() throws {
        let match = try XCTUnwrap(match(500, 990))
        XCTAssertEqual(match.area.id, "a")
        XCTAssertFalse(match.uncertain)
    }

    func testJustOutsideEveryAreaTakesTheNearestButIsUncertain() throws {
        let match = try XCTUnwrap(match(500, -20))
        XCTAssertEqual(match.area.id, "a")
        XCTAssertTrue(match.uncertain)
        XCTAssertNil(self.match(500, -40), "Beyond the margin nothing is offered")
    }

    func testOverlappingAreasPreferTheDeeperOneAndAreUncertain() throws {
        let overlapping = CollectionAreaMap.Layer(name: "test", areas: [
            area("a", 0, 0, 1000, 1000, rules: weeklyFriday),
            area("d", 900, 0, 1900, 1000, rules: weeklyTuesday),
        ])
        // 20 m inside "a" and 80 m inside "d".
        let match = try XCTUnwrap(CollectionAreaMap.match(SIMD2(980, 500), in: overlapping, metresPerUnit: SIMD2(1, 1)))
        XCTAssertEqual(match.area.id, "d")
        XCTAssertTrue(match.uncertain)
    }

    // MARK: - Matching roads (in metres)

    /// Main Road collects on Fridays up to x = 1000 and on Tuesdays beyond; Side Street, collected on
    /// Tuesdays, leaves it at x = 500.
    private var roads: CollectionAreaMap.Layer {
        CollectionAreaMap.Layer(name: "test", roads: [
            road("main-friday", "MAIN ROAD", [SIMD2(0, 0), SIMD2(1000, 0)], rules: weeklyFriday),
            road("main-tuesday", "MAIN ROAD", [SIMD2(1000, 0), SIMD2(2000, 0)], rules: weeklyTuesday),
            road("side", "SIDE STREET", [SIMD2(500, 0), SIMD2(500, 500)], rules: weeklyTuesday),
        ])
    }

    func testAnAddressTakesTheDaysOfItsOwnStreet() throws {
        // By the corner: 30 m from Main Road and 10 m from Side Street.
        let main = try XCTUnwrap(matchRoad(510, 30, street: "Main Rd"))
        XCTAssertEqual(main.rules, weeklyFriday)
        XCTAssertFalse(main.uncertain)
        let side = try XCTUnwrap(matchRoad(510, 30, street: "Side St"))
        XCTAssertEqual(side.rules, weeklyTuesday)
        XCTAssertFalse(side.uncertain)
    }

    func testAStreetMissingNearbyGetsNoDays() {
        XCTAssertNil(matchRoad(510, 30, street: "Other St"))
        XCTAssertNil(matchRoad(510, 30, street: nil))
        XCTAssertNotNil(matchRoad(200, 140, street: "Main Rd"))
        XCTAssertNil(matchRoad(200, 160, street: "Main Rd"), "Beyond the reach nothing is offered")
    }

    func testWhereTheStreetChangesDayItIsUncertain() throws {
        let nearChange = try XCTUnwrap(matchRoad(990, 20, street: "Main Road"))
        XCTAssertEqual(nearChange.rules, weeklyFriday)
        XCTAssertTrue(nearChange.uncertain)
        let pastChange = try XCTUnwrap(matchRoad(1100, 20, street: "MAIN ROAD"))
        XCTAssertEqual(pastChange.rules, weeklyTuesday)
        XCTAssertFalse(pastChange.uncertain)
    }

    func testRoadNamesMatchAcrossSpellings() {
        let key = CollectionAreaMap.roadKey
        XCTAssertEqual(key("Gladstone Rd"), "GLADSTONE ROAD")
        XCTAssertEqual(key("GLADSTONE ROAD"), "GLADSTONE ROAD")
        XCTAssertEqual(key("Te Hāpara Cres"), "TE HAPARA CRESCENT")
        XCTAssertEqual(key("Gladstone Rd S"), "GLADSTONE ROAD SOUTH")
        XCTAssertEqual(key("Gladstone Road South"), "GLADSTONE ROAD SOUTH")
        XCTAssertEqual(key("O’Brien St"), key("OBRIEN STREET"))
        // Only the road type is spelt out, not a word that looks like one elsewhere in the name.
        XCTAssertEqual(key("St Johns Rd"), "ST JOHNS ROAD")
        XCTAssertEqual(key("West St"), "WEST STREET")
        XCTAssertEqual(key("Lytton West"), "LYTTON WEST")
    }

    func testTheStreetComesFromTheAddressesFirstPart() {
        let street = CollectionAreaMap.street(in:)
        XCTAssertEqual(street("12A Gore St, Bluff"), "Gore St")
        XCTAssertEqual(street("2/14 Valley Road, Mount Eden, Auckland 1024"), "Valley Road")
        XCTAssertEqual(street("Mollys Way, Lytton West, Gisborne"), "Mollys Way")
        XCTAssertEqual(street("123 State Highway 35, Tolaga Bay"), "State Highway 35")
        XCTAssertNil(street("12, Gisborne"))
        XCTAssertNil(street(""))
        XCTAssertNil(street(nil))
    }

    // MARK: - File format

    func testDecoderKeepsAreasWithoutDatesAndRejectsOtherFormats() throws {
        let json = """
        {"format":1,"councilId":"test","source":{"publisher":"Test Council","datasets":["Areas"],"url":"https://example.org/areas",\
        "licence":"CC BY 4.0","licenceURL":"https://creativecommons.org/licenses/by/4.0/","retrieved":"2026-11-28"},\
        "layers":[{"name":"collection","areas":[{"id":"a","rules":[],"bbox":[0,0,10,10],"rings":[[0,0,10,0,0,10,-10,0,0,-10]]}]}]}
        """
        let map = try CollectionAreaMap(data: Data(json.utf8))
        let area = try XCTUnwrap(map.layers.first?.areas.first)
        XCTAssertEqual(area.rules, [])
        XCTAssertTrue(area.contains(SIMD2(5, 5)))
        XCTAssertFalse(area.contains(SIMD2(15, 5)))
        XCTAssertTrue(map.isCurrent(at: day(2027, 12, 1)))
        XCTAssertFalse(map.isCurrent(at: day(2028, 1, 3)))
        XCTAssertNil(map.validUntil)
        XCTAssertThrowsError(try CollectionAreaMap(data: Data(json.replacingOccurrences(of: "\"format\":1", with: "\"format\":2").utf8)))
    }

    /// Fortnights read from a council's printed calendar are only offered while that calendar runs.
    func testDecoderStopsOfferingDatesAfterTheCalendarEnds() throws {
        let json = """
        {"format":1,"councilId":"test","source":{"publisher":"Test Council","datasets":["Areas"],"url":"https://example.org/areas",\
        "licence":"CC BY 3.0 NZ","licenceURL":"https://creativecommons.org/licenses/by/3.0/nz/","retrieved":"2026-11-28"},\
        "validUntil":"2026-12-31","layers":[{"name":"collection","areas":[]}]}
        """
        let map = try CollectionAreaMap(data: Data(json.utf8))
        XCTAssertEqual(map.validUntil, day(2026, 12, 31))
        XCTAssertTrue(map.isCurrent(at: day(2026, 12, 31, hour: 23)))
        XCTAssertFalse(map.isCurrent(at: day(2027, 1, 1)))
        XCTAssertThrowsError(try CollectionAreaMap(data: Data(json.replacingOccurrences(of: "2026-12-31", with: "2026-12-32").utf8)))
    }

    /// While the calendar still runs, a draft is offered only when every next date falls within it:
    /// a fortnight that next comes round in January isn't one the calendar vouches for.
    func testNoDraftNeedsADateAfterTheCalendarEnds() throws {
        let json = """
        {"format":1,"councilId":"test","source":{"publisher":"Test Council","datasets":["Areas"],"url":"https://example.org/areas",\
        "licence":"CC BY 3.0 NZ","licenceURL":"https://creativecommons.org/licenses/by/3.0/nz/","retrieved":"2026-11-28"},\
        "validUntil":"2026-12-31","layers":[{"name":"collection","areas":[{"id":"a","bbox":[0,0,10,10],"rings":[[0,0,10,0,0,10,-10,0,0,-10]],\
        "rules":[{"bin":"rubbish","frequency":"weekly","anchor":"2026-12-04"},{"bin":"recycling","frequency":"fortnightly","anchor":"2026-12-18"}]}]}]}
        """
        let map = try CollectionAreaMap(data: Data(json.utf8))
        let council = try XCTUnwrap(CouncilDirectory.council(id: waimakariri))
        let point = CLLocationCoordinate2D(latitude: 0.00005, longitude: 0.00005)
        let within = try XCTUnwrap(map.proposal(at: point, council: council, now: day(2026, 12, 12, hour: 12)))
        XCTAssertEqual(within.schedules.map(\.anchorDate), [day(2026, 12, 18), day(2026, 12, 18)])
        // On 19 December rubbish next goes out on the 25th, but recycling not until 1 January.
        XCTAssertTrue(map.isCurrent(at: day(2026, 12, 19, hour: 12)))
        XCTAssertNil(map.proposal(at: point, council: council, now: day(2026, 12, 19, hour: 12)))
        XCTAssertNil(map.proposal(at: point, council: council, now: day(2026, 12, 26, hour: 12)))
    }

    func testDecoderReadsRoads() throws {
        let json = """
        {"format":1,"councilId":"test","source":{"publisher":"Test Council","datasets":["Roads"],"url":"https://example.org/roads",\
        "licence":"CC BY 4.0","licenceURL":"https://creativecommons.org/licenses/by/4.0/","retrieved":"2026-11-29"},\
        "layers":[{"name":"collection","roads":[{"id":"r","road":"MAIN ROAD","rules":[{"bin":"rubbish","frequency":"weekly","anchor":"2026-12-04"}],\
        "bbox":[0,0,1000,0],"lines":[[0,0,1000,0],[5,5]]}]}]}
        """
        let map = try CollectionAreaMap(data: Data(json.utf8))
        let layer = try XCTUnwrap(map.layers.first)
        XCTAssertTrue(layer.areas.isEmpty)
        let road = try XCTUnwrap(layer.roads.first)
        XCTAssertEqual(road.key, "MAIN ROAD")
        XCTAssertEqual(road.rules, weeklyFriday)
        XCTAssertEqual(road.lines.count, 1, "A line needs two points")
        XCTAssertEqual(road.distance(from: SIMD2(500, 20), metresPerUnit: SIMD2(1, 1)), 20, accuracy: 1e-9)
    }

    // MARK: - Bundled data

    func testBundledAreasDecodeForKnownCouncilsAndAreCurrent() throws {
        let prefix = "collection-areas-"
        let bundled = Set((Bundle.main.urls(forResourcesWithExtension: "json", subdirectory: nil) ?? [])
            .map { $0.deletingPathExtension().lastPathComponent }
            .filter { $0.hasPrefix(prefix) }
            .map { String($0.dropFirst(prefix.count)) })
        XCTAssertEqual(bundled, bundledCouncils)
        for councilID in bundledCouncils {
            let url = try XCTUnwrap(Bundle.main.url(forResource: prefix + councilID, withExtension: "json"), councilID)
            let map = try CollectionAreaMap(data: Data(contentsOf: url))
            XCTAssertEqual(map.councilID, councilID)
            XCTAssertNotNil(CouncilDirectory.council(id: councilID), councilID)
            // The publisher is a council: the area's own, or the one hosting a shared layer.
            XCTAssertTrue(CouncilDirectory.all.contains { $0.name == map.source.publisher }, councilID)
            XCTAssertFalse(map.layers.isEmpty)
            XCTAssertTrue(map.layers.allSatisfy { !$0.areas.isEmpty || !$0.roads.isEmpty }, councilID)
            XCTAssertTrue(map.isCurrent(at: Date()), "Refresh \(councilID) with scripts/build-collection-areas.py, after checking any calendar that has run out")
        }
    }

    func testAcknowledgementsCreditEveryBundledSource() {
        let sources = CollectionAreaSources.all
        XCTAssertEqual(Set(sources.map(\.publisher)), [
            "Christchurch City Council", "Gisborne District Council", "Gore District Council", "Invercargill City Council",
            "Marlborough District Council", "Masterton District Council", "New Plymouth District Council",
            "Palmerston North City Council", "Southland District Council", "Taupō District Council", "Waimakariri District Council",
        ])
        // The three Wairarapa councils share Masterton's layer, listed once.
        XCTAssertEqual(Set(sources).count, sources.count)
        XCTAssertTrue(sources.allSatisfy {
            ["CC BY 4.0", "CC BY 3.0 NZ"].contains($0.licence) && $0.licenceURL.host == "creativecommons.org" && !$0.datasets.isEmpty
        })
    }

    /// Looked up by hand on Christchurch City Council's collection-day page on 28 November 2026:
    /// recycling next on Friday 11 December, organics on Friday 4 December.
    func testChristchurchPropertyMatchesTheCouncilsLookup() async throws {
        let result = await AddressScheduleService().proposal(
            at: CLLocationCoordinate2D(latitude: -43.51378, longitude: 172.59103), councilID: christchurch, now: day(2026, 11, 28, hour: 12))
        let proposal = try XCTUnwrap(result)
        XCTAssertFalse(proposal.nearBoundary)
        XCTAssertEqual(proposal.councilName, "Christchurch City Council")
        XCTAssertEqual(proposal.schedules, [
            schedule(.rubbish, .fortnightly, day(2026, 12, 4)),
            schedule(.recycling, .fortnightly, day(2026, 12, 11)),
            schedule(.organics, .weekly, day(2026, 12, 4)),
        ])
        XCTAssertTrue(proposal.zone.isValid)
        XCTAssertEqual(proposal.zone.id, DataService.manualZoneID)
        XCTAssertTrue(proposal.matches(proposal.zone))
    }

    /// Anchors move forward with the date asked about; the cycle does not.
    func testChristchurchDatesAdvanceWithToday() async throws {
        let result = await AddressScheduleService().proposal(
            at: CLLocationCoordinate2D(latitude: -43.51378, longitude: 172.59103), councilID: christchurch, now: day(2026, 12, 12, hour: 8))
        let proposal = try XCTUnwrap(result)
        XCTAssertEqual(proposal.schedules.first { $0.binType == .recycling }?.anchorDate, day(2026, 12, 25))
        XCTAssertEqual(proposal.schedules.first { $0.binType == .rubbish }?.anchorDate, day(2026, 12, 18))
    }

    /// Matches the bundled data: weekly bags, with the wheelie bin and the glass crate on alternate Mondays.
    func testPalmerstonNorthAlternatesBinAndCrate() async throws {
        let result = await AddressScheduleService().proposal(
            at: CLLocationCoordinate2D(latitude: -40.34, longitude: 175.60), councilID: palmerstonNorth, now: day(2026, 11, 28, hour: 12))
        let proposal = try XCTUnwrap(result)
        XCTAssertFalse(proposal.nearBoundary)
        XCTAssertEqual(proposal.schedules, [
            schedule(.rubbish, .weekly, day(2026, 11, 30)),
            schedule(.recycling, .fortnightly, day(2026, 12, 7)),
            schedule(.glass, .fortnightly, day(2026, 11, 30)),
        ])
    }

    /// Matches the bundled data: waste one Thursday, recycling and glass the next.
    func testMarlboroughAlternatesWasteAndRecycling() async throws {
        let result = await AddressScheduleService().proposal(
            at: CLLocationCoordinate2D(latitude: -41.52064, longitude: 173.9588), councilID: marlborough, now: day(2026, 11, 28, hour: 12))
        let proposal = try XCTUnwrap(result)
        XCTAssertFalse(proposal.nearBoundary)
        XCTAssertEqual(proposal.schedules, [
            schedule(.rubbish, .fortnightly, day(2026, 12, 3)),
            schedule(.recycling, .fortnightly, day(2026, 12, 10)),
            schedule(.glass, .fortnightly, day(2026, 12, 10)),
        ])
    }

    // MARK: - Fortnights read from council calendars

    /// Invercargill City Council's page puts Bluff on Wednesday, Week Two; its Week Two calendar has
    /// the yellow recycling bin out on Wednesday 9 December 2026. Rubbish goes out weekly.
    func testBluffFollowsInvercargillsWeekTwoCalendar() async throws {
        let proposal = try await draft(-46.600826, 168.347941, "invercargill-city-council")
        XCTAssertFalse(proposal.nearBoundary)
        XCTAssertEqual(proposal.schedules, [
            schedule(.rubbish, .weekly, day(2026, 12, 2)),
            schedule(.recycling, .fortnightly, day(2026, 12, 9)),
        ])
        XCTAssertEqual(proposal.source.publisher, "Invercargill City Council")
        XCTAssertEqual(proposal.source.datasets, ["Southland Refuse Collection Days (Environment Southland)"])
    }

    /// Southland District Council's Week Two calendar lists Winton on Monday: rubbish and recycling alternate.
    func testWintonFollowsSouthlandDistrictsWeekTwoCalendar() async throws {
        let proposal = try await draft(-46.153273, 168.328864, "southland-district-council")
        XCTAssertFalse(proposal.nearBoundary)
        XCTAssertEqual(proposal.schedules, [
            schedule(.rubbish, .fortnightly, day(2026, 11, 30)),
            schedule(.recycling, .fortnightly, day(2026, 12, 7)),
        ])
    }

    /// The data puts Te Anau in Week 2 and the council's calendars in Week One, so it gets no draft.
    func testTeAnauGetsNoDraftWhileTheDataAndCalendarsDisagree() async {
        let proposal = await AddressScheduleService().proposal(
            at: CLLocationCoordinate2D(latitude: -45.415687, longitude: 167.711721), councilID: "southland-district-council", now: day(2026, 11, 28, hour: 12))
        XCTAssertNil(proposal)
    }

    /// Gore's calendar gives Wednesday areas recycling in the week of 30 November and rubbish the week after.
    func testGoreWednesdayAreaFollowsTheCalendar() async throws {
        let proposal = try await draft(-46.098286, 168.940529, "gore-district-council")
        XCTAssertEqual(proposal.schedules, [
            schedule(.rubbish, .fortnightly, day(2026, 12, 9)),
            schedule(.recycling, .fortnightly, day(2026, 12, 2)),
        ])
    }

    /// Kaiapoi, Thursday Week 2: organics weekly, recycling and rubbish alternating, and nothing once
    /// the calendar the weeks were read from has ended.
    func testWaimakaririDatesStopWhenItsCalendarEnds() async throws {
        let proposal = try await draft(-43.390371, 172.653150, waimakariri)
        XCTAssertFalse(proposal.nearBoundary)
        XCTAssertEqual(proposal.schedules, [
            schedule(.rubbish, .fortnightly, day(2026, 12, 10)),
            schedule(.recycling, .fortnightly, day(2026, 12, 3)),
            schedule(.organics, .weekly, day(2026, 12, 3)),
        ])
        let url = try XCTUnwrap(Bundle.main.url(forResource: "collection-areas-" + waimakariri, withExtension: "json"))
        let end = try XCTUnwrap(CollectionAreaMap(data: Data(contentsOf: url)).validUntil)
        let point = CLLocationCoordinate2D(latitude: -43.390371, longitude: 172.653150)
        XCTAssertEqual(end, day(2026, 12, 31))
        // On Christmas Eve every bin's next collection is still in the calendar: rubbish and organics
        // that day, recycling on the 31st.
        let christmasEve = await AddressScheduleService().proposal(at: point, councilID: waimakariri, now: day(2026, 12, 24, hour: 12))
        XCTAssertEqual(christmasEve?.schedules, [
            schedule(.rubbish, .fortnightly, day(2026, 12, 24)),
            schedule(.recycling, .fortnightly, day(2026, 12, 31)),
            schedule(.organics, .weekly, day(2026, 12, 24)),
        ])
        // From Christmas Day rubbish next goes out on 7 January, after the calendar ends, so nothing
        // is offered even though the data is still current.
        let christmas = await AddressScheduleService().proposal(at: point, councilID: waimakariri, now: day(2026, 12, 25, hour: 12))
        XCTAssertNil(christmas)
        let lastDay = await AddressScheduleService().proposal(at: point, councilID: waimakariri, now: end.addingTimeInterval(12 * 3600))
        XCTAssertNil(lastDay)
        let afterwards = await AddressScheduleService().proposal(at: point, councilID: waimakariri, now: end.addingTimeInterval(36 * 3600))
        XCTAssertNil(afterwards)
    }

    /// Taupō collects rubbish and recycling weekly, so only the day comes from the data.
    func testTaupoCollectsEverythingWeekly() async throws {
        let proposal = try await draft(-38.694843, 176.087352, "taupo-district-council")
        XCTAssertFalse(proposal.nearBoundary)
        XCTAssertEqual(proposal.schedules, [
            schedule(.rubbish, .weekly, day(2026, 12, 2)),
            schedule(.recycling, .weekly, day(2026, 12, 2)),
            schedule(.glass, .weekly, day(2026, 12, 2)),
        ])
    }

    /// The Wairarapa councils share one layer and one calendar: sticker 1 puts the wheelie bin out in
    /// red weeks (the week of 30 November 2026) and the glass crate in blue weeks.
    func testWairarapaCouncilsShareMastertonsLayer() async throws {
        let masterton = try await draft(-40.949108, 175.661273, "masterton-district-council")
        XCTAssertEqual(masterton.schedules, [
            schedule(.rubbish, .weekly, day(2026, 12, 4)),
            schedule(.recycling, .fortnightly, day(2026, 12, 4)),
            schedule(.glass, .fortnightly, day(2026, 12, 11)),
        ])
        let carterton = try await draft(-41.024807, 175.528123, "carterton-district-council")
        XCTAssertEqual(carterton.schedules, [
            schedule(.rubbish, .weekly, day(2026, 11, 30)),
            schedule(.recycling, .fortnightly, day(2026, 11, 30)),
            schedule(.glass, .fortnightly, day(2026, 12, 7)),
        ])
        XCTAssertEqual(carterton.councilName, "Carterton District Council")
        XCTAssertEqual(carterton.source.publisher, "Masterton District Council")
        XCTAssertEqual(carterton.source.licence, "CC BY 3.0 NZ")
        let martinborough = try await draft(-41.217256, 175.458475, "south-wairarapa-district-council")
        XCTAssertEqual(martinborough.schedules.map(\.anchorDate), [day(2026, 12, 2), day(2026, 12, 2), day(2026, 12, 9)])
        // A Masterton location matched against Carterton's areas gets nothing.
        let elsewhere = await AddressScheduleService().proposal(
            at: CLLocationCoordinate2D(latitude: -40.949108, longitude: 175.661273), councilID: "carterton-district-council", now: day(2026, 11, 28, hour: 12))
        XCTAssertNil(elsewhere)
    }

    /// New Plymouth's properties are merged into blocks by week sticker and day. Blue has recycling in
    /// the week of 30 November 2026, Yellow the week after; food scraps go out weekly.
    func testNewPlymouthFollowsTheWeekStickers() async throws {
        let blue = try await draft(-39.066099, 174.070332, "new-plymouth-district-council")
        XCTAssertFalse(blue.nearBoundary)
        XCTAssertEqual(blue.schedules, [
            schedule(.rubbish, .fortnightly, day(2026, 12, 10)),
            schedule(.recycling, .fortnightly, day(2026, 12, 3)),
            schedule(.glass, .fortnightly, day(2026, 12, 10)),
            schedule(.foodScraps, .weekly, day(2026, 12, 3)),
        ])
        let yellow = try await draft(-39.000816, 174.237959, "new-plymouth-district-council")
        XCTAssertEqual(yellow.schedules, [
            schedule(.rubbish, .fortnightly, day(2026, 12, 1)),
            schedule(.recycling, .fortnightly, day(2026, 12, 8)),
            schedule(.glass, .fortnightly, day(2026, 12, 1)),
            schedule(.foodScraps, .weekly, day(2026, 12, 1)),
        ])
    }

    // MARK: - A day per road

    /// Gisborne gives a collection day for each road and collects rubbish and recycling weekly on it.
    /// The addresses are Apple Maps results, each matched to its own street in the council's data.
    func testGisborneAddressesTakeTheirStreetsDay() async throws {
        let addresses: [(latitude: Double, longitude: Double, address: String, next: Date)] = [
            (-38.674675, 178.080144, "40 Williamson St, Okitū, Gisborne", day(2026, 11, 30)),
            (-38.667392, 178.039584, "40 Hinaki St, Inner Kaiti, Gisborne", day(2026, 12, 1)),
            (-38.650435, 178.004281, "3 Grafton Rd, Te Hāpara, Gisborne", day(2026, 12, 2)),
            (-38.637064, 177.995419, "40 Susan Pl, Lytton West, Gisborne", day(2026, 12, 3)),
            (-38.653783, 177.937869, "40 Bell Rd, Matawhero, Gisborne", day(2026, 12, 4)),
            (-37.888871, 178.325225, "15 Bowling Green Rd, Ruatoria", day(2026, 12, 2)),
        ]
        for entry in addresses {
            let proposal = try await draft(entry.latitude, entry.longitude, gisborne, address: entry.address)
            XCTAssertFalse(proposal.nearBoundary, entry.address)
            XCTAssertEqual(proposal.schedules, [schedule(.rubbish, .weekly, entry.next), schedule(.recycling, .weekly, entry.next)], entry.address)
            XCTAssertEqual(proposal.source.publisher, "Gisborne District Council")
        }
    }

    /// A corner property goes by the street it is addressed to, even when the other is nearer: this
    /// spot is 22 m from De Lautour Road (Tuesday) and 9 m from Hudson Street (Monday).
    func testGisborneCornerFollowsTheAddressedStreet() async throws {
        let deLautour = try await draft(-38.667042, 178.051204, gisborne, address: "5 De Lautour Rd, Kaiti, Gisborne")
        XCTAssertFalse(deLautour.nearBoundary)
        XCTAssertEqual(deLautour.schedules.map(\.anchorDate), [day(2026, 12, 1), day(2026, 12, 1)])
        let hudson = try await draft(-38.667042, 178.051204, gisborne, address: "2 Hudson St, Kaiti, Gisborne")
        XCTAssertEqual(hudson.schedules.map(\.anchorDate), [day(2026, 11, 30), day(2026, 11, 30)])
    }

    /// Gladstone Road is collected on Wednesdays in town and Fridays further out. Near the change the
    /// draft is marked uncertain; 400 m into town it is not.
    func testGisborneRoadThatChangesDayIsUncertainNearTheChange() async throws {
        let nearChange = try await draft(-38.649740, 177.989206, gisborne, address: "Gladstone Rd, Gisborne")
        XCTAssertTrue(nearChange.nearBoundary)
        XCTAssertEqual(nearChange.schedules.map(\.anchorDate), [day(2026, 12, 2), day(2026, 12, 2)])
        let inTown = try await draft(-38.650573, 177.993566, gisborne, address: "Gladstone Rd, Gisborne")
        XCTAssertFalse(inTown.nearBoundary)
    }

    /// Without the street, or with one the data doesn't have there, Gisborne gives no draft.
    func testGisborneNeedsTheStreet() async {
        let service = AddressScheduleService()
        let now = day(2026, 11, 28, hour: 12)
        let hinaki = CLLocationCoordinate2D(latitude: -38.667392, longitude: 178.039584)
        let withoutAddress = await service.proposal(at: hinaki, councilID: gisborne, now: now)
        XCTAssertNil(withoutAddress)
        let unknownStreet = await service.proposal(at: hinaki, address: "40 Nowhere St, Gisborne", councilID: gisborne, now: now)
        XCTAssertNil(unknownStreet)
        // Grafton Road is in Gisborne, about 90 km from Ruatoria.
        let elsewhere = await service.proposal(at: CLLocationCoordinate2D(latitude: -37.888871, longitude: 178.325225),
                                               address: "15 Grafton Rd, Ruatoria", councilID: gisborne, now: now)
        XCTAssertNil(elsewhere)
    }

    func testNoDraftWhereTheDataHasNoDates() async {
        let service = AddressScheduleService()
        let now = day(2026, 11, 28, hour: 12)
        // Blenheim's inner-city daily collection is left to the person, not given the next area's days.
        let innerBlenheim = await service.proposal(at: CLLocationCoordinate2D(latitude: -41.5143, longitude: 173.95928), councilID: marlborough, now: now)
        XCTAssertNil(innerBlenheim)
        // Out in Pegasus Bay, and a Christchurch location matched against another council's areas.
        let sea = await service.proposal(at: CLLocationCoordinate2D(latitude: -43.50, longitude: 172.80), councilID: christchurch, now: now)
        XCTAssertNil(sea)
        let wrongCouncil = await service.proposal(at: CLLocationCoordinate2D(latitude: -43.51378, longitude: 172.59103), councilID: marlborough, now: now)
        XCTAssertNil(wrongCouncil)
    }

    func testNoDraftWithoutOpenDataOrWhenTheDataIsOld() async {
        let service = AddressScheduleService()
        let auckland = await service.proposal(at: CLLocationCoordinate2D(latitude: -36.8485, longitude: 174.7633), councilID: CouncilDirectory.auckland.id)
        XCTAssertNil(auckland)
        let unknown = await service.proposal(at: CLLocationCoordinate2D(latitude: -43.51378, longitude: 172.59103), councilID: "nowhere")
        XCTAssertNil(unknown)
        let old = await service.proposal(at: CLLocationCoordinate2D(latitude: -43.51378, longitude: 172.59103), councilID: christchurch, now: day(2028, 2, 1))
        XCTAssertNil(old)
    }

    func testLookupKeyNeedsALocationAndACouncil() {
        let point = CLLocationCoordinate2D(latitude: -43.51378, longitude: 172.59103)
        XCTAssertNil(AddressScheduleProposal.key(for: nil, councilID: christchurch))
        XCTAssertNil(AddressScheduleProposal.key(for: point, councilID: nil))
        XCTAssertNotEqual(AddressScheduleProposal.key(for: point, councilID: christchurch), AddressScheduleProposal.key(for: point, councilID: marlborough))
    }

    // MARK: - Helpers

    private func match(_ x: Double, _ y: Double) -> (area: CollectionAreaMap.Area, uncertain: Bool)? {
        CollectionAreaMap.match(SIMD2(x, y), in: layer, metresPerUnit: SIMD2(1, 1))
    }

    private func ring(_ x0: Double, _ y0: Double, _ x1: Double, _ y1: Double) -> [SIMD2<Double>] {
        [SIMD2(x0, y0), SIMD2(x1, y0), SIMD2(x1, y1), SIMD2(x0, y1), SIMD2(x0, y0)]
    }

    private func area(_ id: String, _ x0: Double, _ y0: Double, _ x1: Double, _ y1: Double,
                      rules: Set<Rule>, holes: [[SIMD2<Double>]] = []) -> CollectionAreaMap.Area {
        CollectionAreaMap.Area(id: id, rules: rules, minimum: SIMD2(x0, y0), maximum: SIMD2(x1, y1),
                               rings: [ring(x0, y0, x1, y1)] + holes)
    }

    private func road(_ id: String, _ name: String, _ line: [SIMD2<Double>], rules: Set<Rule>) -> CollectionAreaMap.Road {
        let xs = line.map(\.x), ys = line.map(\.y)
        return CollectionAreaMap.Road(id: id, key: CollectionAreaMap.roadKey(name), rules: rules,
                                      minimum: SIMD2(xs.min()!, ys.min()!), maximum: SIMD2(xs.max()!, ys.max()!), lines: [line])
    }

    private func matchRoad(_ x: Double, _ y: Double, street: String?) -> (rules: Set<Rule>, uncertain: Bool)? {
        CollectionAreaMap.matchRoad(SIMD2(x, y), street: street, in: roads, metresPerUnit: SIMD2(1, 1))
    }

    /// The draft for an address on 28 November 2026.
    private func draft(_ latitude: Double, _ longitude: Double, _ councilID: String, address: String? = nil,
                       file: StaticString = #filePath, line: UInt = #line) async throws -> AddressScheduleProposal {
        let result = await AddressScheduleService().proposal(
            at: CLLocationCoordinate2D(latitude: latitude, longitude: longitude), address: address, councilID: councilID,
            now: day(2026, 11, 28, hour: 12))
        return try XCTUnwrap(result, councilID, file: file, line: line)
    }

    private func schedule(_ bin: BinType, _ frequency: Frequency, _ anchor: Date) -> CollectionSchedule {
        CollectionSchedule(id: bin.rawValue, binType: bin, frequency: frequency, anchorDate: anchor)
    }

    private func day(_ year: Int, _ month: Int, _ day: Int, hour: Int = 0) -> Date {
        ScheduleEngine.collectionCalendar.date(from: DateComponents(year: year, month: month, day: day, hour: hour))!
    }
}
