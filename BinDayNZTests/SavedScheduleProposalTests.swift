import XCTest
@testable import BinDayNZ

@MainActor
final class SavedScheduleProposalTests: XCTestCase {
    func testAucklandThursdayTemplatesFromSaturday() throws {
        let saturday = date(2026, 11, 28)
        try assertThursdayProposal("odd", now: saturday, weekly: date(2026, 12, 3), recycling: date(2026, 12, 3))
        try assertThursdayProposal("even", now: saturday, weekly: date(2026, 12, 3), recycling: date(2026, 12, 10))
    }

    func testAucklandThursdayTemplatesCanStartOnTheSameDay() throws {
        let thursday = date(2026, 12, 3, hour: 14)
        try assertThursdayProposal("odd", now: thursday, weekly: date(2026, 12, 3), recycling: date(2026, 12, 3))
        try assertThursdayProposal("even", now: thursday, weekly: date(2026, 12, 3), recycling: date(2026, 12, 10))
    }

    func testAucklandThursdayTemplatesRetainTheirPhaseAfterThe53WeekYear() throws {
        let thursday = date(2027, 1, 7)
        try assertThursdayProposal("odd", now: thursday, weekly: thursday, recycling: date(2027, 1, 14))
        try assertThursdayProposal("even", now: thursday, weekly: thursday, recycling: thursday)
    }

    func testLegacyManualScheduleUsesEachBinsOwnDayAndFrequency() throws {
        let profile = aucklandProfile(zoneID: "akl-dynamic-4-odd")
        let legacy = """
        [
          {"id":"old-rubbish","binType":"rubbish","frequency":"weekly","dayOfWeek":7},
          {"id":"old-recycling","binType":"recycling","frequency":"fortnightly","dayOfWeek":4,"weekPattern":"even"},
          {"id":"old-food","binType":"foodScraps","frequency":"weekly","dayOfWeek":1,"weekPattern":null}
        ]
        """
        profile.manualSchedulesJSON = legacy

        let proposal = try XCTUnwrap(SavedScheduleProposal.zone(for: profile, now: date(2026, 11, 28)))
        XCTAssertTrue(proposal.isValid)
        XCTAssertEqual(proposal.schedules, [
            CollectionSchedule(id: "old-rubbish", binType: .rubbish, frequency: .weekly, anchorDate: date(2026, 11, 29)),
            CollectionSchedule(id: "old-recycling", binType: .recycling, frequency: .fortnightly, anchorDate: date(2026, 12, 10)),
            CollectionSchedule(id: "old-food", binType: .foodScraps, frequency: .weekly, anchorDate: date(2026, 11, 30))
        ])
        XCTAssertEqual(profile.manualSchedulesJSON, legacy)
        XCTAssertNil(profile.scheduleConfirmedAt)
        XCTAssertNil(DataService.shared.zone(for: profile))
    }

    func testUnsupportedTemplatesAndCouncilsHaveNoProposal() {
        let now = date(2026, 11, 28)
        for zoneID in [nil, "akl-central", "akl-dynamic-0-odd", "akl-dynamic-8-odd",
                       "akl-dynamic-04-even", "akl-dynamic-4-unknown", "akl-dynamic-4-even-extra"] {
            XCTAssertNil(SavedScheduleProposal.zone(for: aucklandProfile(zoneID: zoneID), now: now))
        }

        let profile = aucklandProfile(zoneID: "akl-dynamic-4-odd")
        profile.councilId = "wellington-city-council"
        XCTAssertNil(SavedScheduleProposal.zone(for: profile, now: now))
        profile.manualSchedulesJSON = #"[{"id":"old","binType":"rubbish","frequency":"weekly","dayOfWeek":1}]"#
        XCTAssertNil(SavedScheduleProposal.zone(for: profile, now: now))
    }

    func testMalformedOrInvalidManualDataDoesNotFallBackToATemplate() {
        let profile = aucklandProfile(zoneID: "akl-dynamic-4-odd")
        let now = date(2026, 11, 28)
        for json in [
            "not-json",
            "{}",
            "[]",
            #"[{"id":"old","binType":"recycling","frequency":"fortnightly","dayOfWeek":4}]"#,
            #"[{"id":"old","binType":"inorganic","frequency":"weekly","dayOfWeek":4}]"#,
            #"[{"id":"old","binType":"glass","frequency":"weekly","dayOfWeek":4}]"#,
            #"[{"id":"old","binType":"rubbish","frequency":"weekly","dayOfWeek":8}]"#
        ] {
            profile.manualSchedulesJSON = json
            XCTAssertNil(SavedScheduleProposal.zone(for: profile, now: now), json)
        }
    }

    func testCurrentScheduleIsKeptOnlyWhenValid() throws {
        let profile = aucklandProfile(zoneID: "akl-dynamic-4-odd")
        let now = date(2026, 11, 28)
        let schedule = CollectionSchedule(id: "saved", binType: .rubbish, frequency: .weekly,
                                          anchorDate: date(2026, 11, 26))
        profile.manualSchedulesJSON = String(decoding: try JSONEncoder().encode([schedule]), as: UTF8.self)
        let proposal = try XCTUnwrap(SavedScheduleProposal.zone(for: profile, now: now))
        XCTAssertTrue(proposal.isValid)
        XCTAssertEqual(proposal.schedules, [schedule])

        profile.manualSchedulesJSON = String(decoding: try JSONEncoder().encode([schedule, schedule]), as: UTF8.self)
        XCTAssertNil(SavedScheduleProposal.zone(for: profile, now: now))
    }

    private func assertThursdayProposal(_ parity: String, now: Date, weekly: Date, recycling: Date,
                                        file: StaticString = #filePath, line: UInt = #line) throws {
        let profile = aucklandProfile(zoneID: "akl-dynamic-4-\(parity)")
        let proposal = try XCTUnwrap(SavedScheduleProposal.zone(for: profile, now: now), file: file, line: line)
        XCTAssertTrue(proposal.isValid, file: file, line: line)
        XCTAssertEqual(proposal.schedules, [
            CollectionSchedule(id: "rubbish", binType: .rubbish, frequency: .weekly, anchorDate: weekly),
            CollectionSchedule(id: "recycling", binType: .recycling, frequency: .fortnightly, anchorDate: recycling),
            CollectionSchedule(id: "foodScraps", binType: .foodScraps, frequency: .weekly, anchorDate: weekly)
        ], file: file, line: line)
        XCTAssertNil(profile.manualSchedulesJSON, file: file, line: line)
        XCTAssertNil(profile.scheduleConfirmedAt, file: file, line: line)
        XCTAssertNil(DataService.shared.zone(for: profile), file: file, line: line)
    }

    private func aucklandProfile(zoneID: String?) -> UserProfile {
        let profile = UserProfile()
        profile.councilId = CouncilDirectory.auckland.id
        profile.zoneId = zoneID
        profile.hasCompletedOnboarding = true
        return profile
    }

    private func date(_ year: Int, _ month: Int, _ day: Int, hour: Int = 0) -> Date {
        ScheduleEngine.collectionCalendar.date(from: DateComponents(year: year, month: month, day: day, hour: hour))!
    }
}
