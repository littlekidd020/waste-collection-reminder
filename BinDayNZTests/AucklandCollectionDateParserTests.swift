import XCTest
@testable import BinDayNZ

@MainActor
final class AucklandCollectionDateParserTests: XCTestCase {
    func testThursdayHouseholdCardWithNoFoodScrapsService() throws {
        let page = try decode("""
        {
          "body": [
            {"iconClasses":"acpl-icon rubbish","dateText":"Thursday, 3 December"},
            {"iconClasses":"acpl-icon food-waste","dateText":""},
            {"iconClasses":"acpl-icon recycle","dateText":"Thursday, 10 December"}
          ],
          "footer": [
            {"iconClasses":"acpl-icon rubbish","paragraphText":"Collection day: Thursday, weekly except after a public holiday."},
            {"iconClasses":"acpl-icon food-waste","paragraphText":"This property is listed as out of food scraps service area and will not receive collection service."},
            {"iconClasses":"acpl-icon recycle","paragraphText":"Collection day: Thursday, fortnightly except after a public holiday."}
          ]
        }
        """)

        let proposal = try checkedProposal(page, now: date(2026, 11, 28))
        XCTAssertEqual(proposal.zone.schedules, [
            schedule(.rubbish, .weekly, date(2026, 12, 3)),
            schedule(.recycling, .fortnightly, date(2026, 12, 10))
        ])
        XCTAssertEqual(proposal.assumedFrequencyBins, [])
    }

    func testTuesdayHouseholdCardMapsAllThreeBins() throws {
        let page = try decode("""
        {
          "body": [
            {"iconClasses":"acpl-icon rubbish","dateText":"Tuesday, 1 December"},
            {"iconClasses":"acpl-icon food-waste","dateText":"Tuesday, 1 December"},
            {"iconClasses":"acpl-icon recycle","dateText":"Tuesday, 1 December"}
          ],
          "footer": [
            {"iconClasses":"acpl-icon rubbish","paragraphText":"Collection day: Tuesday, weekly except after a public holiday."},
            {"iconClasses":"acpl-icon food-waste","paragraphText":"Collection day: Tuesday, weekly except after a public holiday."},
            {"iconClasses":"acpl-icon recycle","paragraphText":"Collection day: Tuesday, fortnightly except after a public holiday."}
          ]
        }
        """)

        let collectionDay = date(2026, 12, 1)
        let proposal = try checkedProposal(page, now: date(2026, 11, 28))
        XCTAssertEqual(proposal.zone.schedules, [
            schedule(.rubbish, .weekly, collectionDay),
            schedule(.recycling, .fortnightly, collectionDay),
            schedule(.foodScraps, .weekly, collectionDay)
        ])
        XCTAssertEqual(proposal.assumedFrequencyBins, [])
    }

    func testMissingAndEmptyDatesAreIgnoredEvenWithFooterCadence() throws {
        let page = try decode("""
        {
          "body": [
            {"iconClasses":"acpl-icon rubbish","dateText":"Thursday, 3 December"},
            {"iconClasses":"acpl-icon recycle"},
            {"iconClasses":"acpl-icon food-waste","dateText":"  "}
          ],
          "footer": [
            {"iconClasses":"acpl-icon recycle","paragraphText":"Collection day: Thursday, fortnightly."}
          ]
        }
        """)
        let proposal = try checkedProposal(page, now: date(2026, 11, 28))
        XCTAssertEqual(proposal.zone.schedules.map(\.binType), [.rubbish])
        XCTAssertEqual(proposal.assumedFrequencyBins, [.rubbish])
    }

    func testMissingFooterUsesDefaultsAndFlexibleBodyText() throws {
        let page = makePage([
            body("acpl-icon rubbish", " Thursday,  3 December "),
            body("recycle extra-class acpl-icon", "Thursday 10 December"),
            body("acpl-icon food-waste", "Thursday, 3 December")
        ])
        let proposal = try checkedProposal(page, now: date(2026, 11, 28))
        XCTAssertEqual(proposal.zone.schedules, [
            schedule(.rubbish, .weekly, date(2026, 12, 3)),
            schedule(.recycling, .fortnightly, date(2026, 12, 10)),
            schedule(.foodScraps, .weekly, date(2026, 12, 3))
        ])
        XCTAssertEqual(proposal.assumedFrequencyBins, [.rubbish, .recycling, .foodScraps])
    }

    func testJanuaryUsesNextYearWhenReadInDecember() throws {
        let page = makePage([body("acpl-icon recycle", "Friday, 1 January")])
        let proposal = try checkedProposal(page, now: date(2026, 12, 31))
        XCTAssertEqual(proposal.zone.schedules.first?.anchorDate, date(2027, 1, 1))
    }

    func testTodayIsAcceptedAfterMidnight() throws {
        let page = makePage([body("acpl-icon rubbish", "Thursday, 3 December")])
        let proposal = try checkedProposal(page, now: date(2026, 12, 3, hour: 17))
        XCTAssertEqual(proposal.zone.schedules.first?.anchorDate, date(2026, 12, 3))
    }

    func testNearbyPastDateIsRejected() {
        let page = makePage([body("acpl-icon rubbish", "Tuesday, 1 December")])
        XCTAssertNil(AucklandCollectionDateParser.proposal(from: page, now: date(2026, 12, 3)))
    }

    func testNextDateWindowIncludesDay21AndRejectsDay22() throws {
        let page = makePage([
            body("acpl-icon rubbish", "Thursday, 24 December"),
            body("acpl-icon recycle", "Friday, 25 December")
        ])
        let proposal = try checkedProposal(page, now: date(2026, 12, 3, hour: 17))
        XCTAssertEqual(proposal.zone.schedules, [schedule(.rubbish, .weekly, date(2026, 12, 24))])
        XCTAssertEqual(proposal.assumedFrequencyBins, [.rubbish])
    }

    func testWeekdayMismatchAndImpossibleDatesAreRejected() {
        let now = date(2026, 11, 28)
        for text in ["Friday, 3 December", "Tuesday, 31 November"] {
            let page = makePage([body("acpl-icon rubbish", text)])
            XCTAssertNil(AucklandCollectionDateParser.proposal(from: page, now: now))
        }
    }

    func testUnknownOrMissingIconsAreIgnored() {
        let page = makePage([
            body("acpl-icon glass", "Thursday, 3 December"),
            body("rubbish", "Thursday, 3 December"),
            body("acpl-icon rubbish recycle", "Thursday, 3 December")
        ])
        XCTAssertNil(AucklandCollectionDateParser.proposal(from: page, now: date(2026, 11, 28)))
    }

    func testEmptyPageReturnsNil() {
        XCTAssertNil(AucklandCollectionDateParser.proposal(from: makePage([]), now: date(2026, 11, 28)))
    }

    func testConflictingDatesDiscardOnlyTheAffectedBin() throws {
        let page = makePage([
            body("acpl-icon rubbish", "Thursday, 3 December"),
            body("acpl-icon rubbish", "Friday, 4 December"),
            body("acpl-icon recycle", "Thursday, 3 December"),
            body("acpl-icon recycle", "Thursday, 3 December")
        ])
        let proposal = try checkedProposal(page, now: date(2026, 11, 28))
        XCTAssertEqual(proposal.zone.schedules.map(\.binType), [.recycling])
        XCTAssertEqual(proposal.assumedFrequencyBins, [.recycling])
    }

    func testWeeklyHolidayShiftUsesNearestRegularDayAndRollsItForwardIfNeeded() throws {
        let page = makePage([body("acpl-icon rubbish", "Wednesday, 2 December")], footer: [
            footer("acpl-icon rubbish", "Collection day: Tuesday, weekly except after a public holiday.")
        ])
        let beforeRegularDay = try checkedProposal(page, now: date(2026, 12, 1))
        XCTAssertEqual(beforeRegularDay.zone.schedules, [schedule(.rubbish, .weekly, date(2026, 12, 1))])
        let afterRegularDay = try checkedProposal(page, now: date(2026, 12, 2))
        XCTAssertEqual(afterRegularDay.zone.schedules, [schedule(.rubbish, .weekly, date(2026, 12, 8))])
    }

    func testNearestRegularDayCanBeAfterTheDisplayedDate() throws {
        let page = makePage([body("acpl-icon rubbish", "Wednesday, 2 December")], footer: [
            footer("acpl-icon rubbish", "Collection day: Thursday, weekly.")
        ])
        let proposal = try checkedProposal(page, now: date(2026, 12, 2))
        XCTAssertEqual(proposal.zone.schedules, [schedule(.rubbish, .weekly, date(2026, 12, 3))])
    }

    func testFortnightlyHolidayShiftKeepsTheRegularWeek() throws {
        let page = makePage([body("acpl-icon recycle", "Wednesday, 2 December")], footer: [
            footer("acpl-icon recycle", "Collection day: Tuesday, fortnightly except after a public holiday.")
        ])
        let proposal = try checkedProposal(page, now: date(2026, 12, 2))
        XCTAssertEqual(proposal.zone.schedules, [schedule(.recycling, .fortnightly, date(2026, 12, 15))])
        XCTAssertEqual(proposal.assumedFrequencyBins, [])
    }

    func testCadenceIsCaseInsensitiveAndIndependentOfRegularWeekday() throws {
        let page = makePage([
            body("acpl-icon rubbish", "Wednesday, 2 December"),
            body("acpl-icon recycle", "Wednesday, 2 December"),
            body("acpl-icon food-waste", "Wednesday, 2 December")
        ], footer: [
            footer("acpl-icon rubbish", "Collection day: FoRtNiGhTlY."),
            footer("acpl-icon recycle", "Collection day: THURSDAY, WEEKLY."),
            footer("acpl-icon food-waste", "Collection day: Thursday.")
        ])
        let proposal = try checkedProposal(page, now: date(2026, 12, 2))
        XCTAssertEqual(proposal.zone.schedules, [
            schedule(.rubbish, .fortnightly, date(2026, 12, 2)),
            schedule(.recycling, .weekly, date(2026, 12, 3)),
            schedule(.foodScraps, .weekly, date(2026, 12, 3))
        ])
        XCTAssertEqual(proposal.assumedFrequencyBins, [.foodScraps])
    }

    func testOutOfServiceFooterSuppressesAnOtherwiseValidBodyDate() throws {
        let page = makePage([
            body("acpl-icon rubbish", "Thursday, 3 December"),
            body("acpl-icon food-waste", "Thursday, 3 December")
        ], footer: [
            footer("acpl-icon food-waste", "This property is listed as out of food scraps service area and will not receive collection service.")
        ])
        let proposal = try checkedProposal(page, now: date(2026, 11, 28))
        XCTAssertEqual(proposal.zone.schedules.map(\.binType), [.rubbish])
        XCTAssertEqual(proposal.assumedFrequencyBins, [.rubbish])
    }

    private func makePage(_ body: [AucklandCollectionDateParser.BodyItem],
                      footer: [AucklandCollectionDateParser.FooterItem] = []) -> AucklandCollectionDateParser.Page {
        AucklandCollectionDateParser.Page(body: body, footer: footer)
    }

    private func body(_ icons: String, _ text: String?) -> AucklandCollectionDateParser.BodyItem {
        AucklandCollectionDateParser.BodyItem(iconClasses: icons, dateText: text)
    }

    private func footer(_ icons: String, _ text: String) -> AucklandCollectionDateParser.FooterItem {
        AucklandCollectionDateParser.FooterItem(iconClasses: icons, paragraphText: text)
    }

    private func decode(_ json: String) throws -> AucklandCollectionDateParser.Page {
        try JSONDecoder().decode(AucklandCollectionDateParser.Page.self, from: Data(json.utf8))
    }

    private func checkedProposal(_ page: AucklandCollectionDateParser.Page, now: Date,
                          file: StaticString = #filePath, line: UInt = #line) throws -> AucklandCollectionDateParser.Proposal {
        let proposal = try XCTUnwrap(AucklandCollectionDateParser.proposal(from: page, now: now), file: file, line: line)
        XCTAssertTrue(proposal.zone.isValid, file: file, line: line)
        return proposal
    }

    private func schedule(_ bin: BinType, _ frequency: Frequency, _ anchor: Date) -> CollectionSchedule {
        CollectionSchedule(id: bin.rawValue, binType: bin, frequency: frequency, anchorDate: anchor)
    }

    private func date(_ year: Int, _ month: Int, _ day: Int, hour: Int = 0) -> Date {
        ScheduleEngine.collectionCalendar.date(from: DateComponents(year: year, month: month, day: day, hour: hour))!
    }
}
