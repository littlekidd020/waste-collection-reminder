import XCTest
@testable import BinDayNZ

final class AucklandCollectionNavigationTests: XCTestCase {
    func testPropertyRouteIgnoresFragmentsWithoutDroppingTheQuery() throws {
        let base = CouncilDirectory.auckland.collectionDayURL.deletingPathExtension().appendingPathComponent("12345.html")
        let property = try XCTUnwrap(URL(string: base.absoluteString + "?ref=search"))
        let withFragment = try XCTUnwrap(URL(string: property.absoluteString + "#household"))

        XCTAssertEqual(AucklandCollectionNavigation.route(for: property), .property)
        XCTAssertEqual(AucklandCollectionNavigation.route(for: withFragment), .property)
        XCTAssertEqual(AucklandCollectionNavigation.withoutFragment(withFragment), property)
    }

    func testSearchAndOtherCouncilPagesAreDistinctRoutes() throws {
        let search = CouncilDirectory.auckland.collectionDayURL
        let other = try XCTUnwrap(URL(string: "https://www.aucklandcouncil.govt.nz/en/parks-recreation.html"))
        let malformedProperty = search.deletingPathExtension().appendingPathComponent("abc.html")

        XCTAssertEqual(AucklandCollectionNavigation.route(for: search), .search)
        XCTAssertEqual(AucklandCollectionNavigation.route(for: other), .council)
        XCTAssertEqual(AucklandCollectionNavigation.route(for: malformedProperty), .council)
    }

    func testOnlyHTTPSOnTheCouncilHostIsAllowed() throws {
        for address in [
            "https://my.aucklandcouncil.govt.nz/",
            "https://www.aucklandcouncil.govt.nz.example.com/",
            "http://www.aucklandcouncil.govt.nz/",
            "https://www.aucklandcouncil.govt.nz:8080/"
        ] {
            let url = try XCTUnwrap(URL(string: address))
            XCTAssertEqual(AucklandCollectionNavigation.route(for: url), .other, address)
        }
    }
}

final class AucklandCollectionPollTests: XCTestCase {
    func testFirstProposalWaitsThenMatchingProposalIsDeliveredOnce() {
        var poll = AucklandCollectionPoll()
        let generation = poll.begin()
        let page = makePage("Thursday, 3 December")

        guard case .wait = poll.receive(page: page, proposal: proposal, generation: generation, timedOut: false) else {
            return XCTFail("The first read should keep polling")
        }
        guard case let .accept(accepted) = poll.receive(page: page, proposal: proposal, generation: generation, timedOut: false) else {
            return XCTFail("Two matching reads should deliver the proposal")
        }
        XCTAssertEqual(accepted.zone, proposal.zone)
        guard case .stale = poll.receive(page: page, proposal: proposal, generation: generation, timedOut: false) else {
            return XCTFail("A delivered proposal should consume the generation")
        }
    }

    func testDifferingReadsKeepPollingUntilTheLatestPageRepeats() {
        var poll = AucklandCollectionPoll()
        let generation = poll.begin()
        let first = makePage("Thursday, 3 December")
        let second = makePage("Friday, 4 December")

        guard case .wait = poll.receive(page: first, proposal: proposal, generation: generation, timedOut: false),
              case .wait = poll.receive(page: second, proposal: proposal, generation: generation, timedOut: false),
              case .accept = poll.receive(page: second, proposal: proposal, generation: generation, timedOut: false) else {
            return XCTFail("A changed page needs a fresh pair of matching reads")
        }
    }

    func testReadWithoutProposalBreaksTheRunOfConsecutiveReads() {
        var poll = AucklandCollectionPoll()
        let generation = poll.begin()
        let page = makePage("Thursday, 3 December")

        guard case .wait = poll.receive(page: page, proposal: proposal, generation: generation, timedOut: false),
              case .wait = poll.receive(page: page, proposal: nil, generation: generation, timedOut: false),
              case .wait = poll.receive(page: page, proposal: proposal, generation: generation, timedOut: false),
              case .accept = poll.receive(page: page, proposal: proposal, generation: generation, timedOut: false) else {
            return XCTFail("An unusable read should reset the matching pair")
        }
    }

    func testTimeoutConsumesTheGenerationEvenWithMatchingData() {
        var poll = AucklandCollectionPoll()
        let generation = poll.begin()
        let page = makePage("Thursday, 3 December")

        guard case .wait = poll.receive(page: page, proposal: proposal, generation: generation, timedOut: false),
              case .noDates = poll.receive(page: page, proposal: proposal, generation: generation, timedOut: true),
              case .stale = poll.receive(page: nil, proposal: nil, generation: generation, timedOut: true) else {
            return XCTFail("A generation should deliver the timeout once")
        }
    }

    func testStaleGenerationCannotDeliverOrResetTheActivePoll() {
        var poll = AucklandCollectionPoll()
        let oldGeneration = poll.begin()
        let activeGeneration = poll.begin()
        let page = makePage("Thursday, 3 December")

        guard case .wait = poll.receive(page: page, proposal: proposal, generation: activeGeneration, timedOut: false),
              case .stale = poll.receive(page: page, proposal: proposal, generation: oldGeneration, timedOut: true),
              case .accept = poll.receive(page: page, proposal: proposal, generation: activeGeneration, timedOut: false) else {
            return XCTFail("A stale read should leave the active poll alone")
        }
    }

    func testCancelInvalidatesTheActiveGeneration() {
        var poll = AucklandCollectionPoll()
        let generation = poll.begin()
        poll.cancel()

        guard case .stale = poll.receive(page: makePage("Thursday, 3 December"), proposal: proposal,
                                        generation: generation, timedOut: false) else {
            return XCTFail("A cancelled generation should deliver nothing")
        }
    }

    private func makePage(_ date: String) -> AucklandCollectionDateParser.Page {
        .init(body: [.init(iconClasses: "acpl-icon rubbish", dateText: date)], footer: [])
    }

    private let proposal = AucklandCollectionDateParser.Proposal(
        zone: CollectionZone(id: "manual", name: "Manual", suburbs: [], schedules: [
            CollectionSchedule(id: "rubbish", binType: .rubbish, frequency: .weekly, anchorDate: Date(timeIntervalSince1970: 0))
        ]),
        assumedFrequencyBins: [.rubbish]
    )
}
