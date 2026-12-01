import XCTest

/// Captures the App Store listing screenshots. Run on a simulator with the app uninstalled and the
/// status bar overridden (see docs/store-listing-1.2.md). Reminders are granted so Today shows the
/// scheduled state. Sample schedule: rubbish weekly, recycling and food scraps fortnightly on
/// alternate weeks. Attachments are exported from the result bundle with xcresulttool.
final class StoreScreenshotUITests: XCTestCase {
    private var app: XCUIApplication!

    private let baseArguments = ["-AppleLanguages", "(en)", "-AppleLocale", "en_NZ"]

    override func setUpWithError() throws {
        continueAfterFailure = false
        app = XCUIApplication()
        app.launchArguments = baseArguments
        // The 2.1 tests seed the sample household and set their own launch flags.
        if name.contains("Sort") || name.contains("Council") || name.contains("Address") { return }
        app.launch()
    }

    /// 2.1: Sort result and "not sure" with debug fixtures (the Simulator has no camera). Debug
    /// flags: see BinDayNZ/App/LensDebug.swift. The sample household is Auckland (DebugSeed).
    func testCaptureSortScreenshots() throws {
        app.launchArguments = baseArguments + ["-BinDaySeedSample", "-LensFixture", "glass-jar"]
        app.launch()
        XCTAssertTrue(tab("Sort").waitForExistence(timeout: 15))
        tab("Sort").tap()
        sleep(6)
        capture("N1-sort-result")
        app.terminate()

        app.launchArguments = baseArguments + ["-BinDaySeedSample", "-LensState", "unsure"]
        app.launch()
        XCTAssertTrue(tab("Sort").waitForExistence(timeout: 15))
        tab("Sort").tap()
        XCTAssertTrue(app.staticTexts["Not sure about this one."].waitForExistence(timeout: 15))
        sleep(2)
        capture("N2-sort-not-sure")
    }

    /// 2.1: Auckland Council's real web page, loaded in the app's lookup sheet. Needs a network.
    func testCaptureCouncilPageScreenshot() throws {
        app.launchArguments = baseArguments + ["-BinDaySeedSample"]
        app.launch()
        XCTAssertTrue(tab("Today").waitForExistence(timeout: 15))
        let settings = app.buttons["Settings"].firstMatch
        XCTAssertTrue(settings.waitForExistence(timeout: 5))
        settings.tap()
        let change = app.buttons["Change schedule"].firstMatch
        reveal(change)
        change.tap()
        let lookup = app.buttons["Get dates from Auckland Council"].firstMatch
        reveal(lookup)
        lookup.tap()
        sleep(45) // the council's page loads over the network
        capture("N4-council-page")
    }

    /// 2.1: dates drafted from an address, for a council that publishes open data (Christchurch).
    /// Run with `-only-testing` after the setup flow is reachable: onboarding, address, council.
    func testCaptureAddressDraftScreenshot() throws {
        app.launch()
        XCTAssertTrue(app.buttons["Get Started"].waitForExistence(timeout: 10))
        app.buttons["Get Started"].tap()
        let field = app.textFields.firstMatch
        XCTAssertTrue(field.waitForExistence(timeout: 10))
        field.tap()
        field.typeText(ProcessInfo.processInfo.environment["BINDAY_SHOT_ADDRESS"] ?? "Christchurch Town Hall")
        sleep(4)
        capture("N3-address-suggestions")
        let suggestion = app.buttons.matching(NSPredicate(format: "label CONTAINS[c] %@", "Christchurch")).firstMatch
        XCTAssertTrue(suggestion.waitForExistence(timeout: 10), "A Christchurch suggestion must appear")
        suggestion.tap()
        let note = app.staticTexts.matching(NSPredicate(format: "label CONTAINS %@", "open data for your address")).firstMatch
        XCTAssertTrue(note.waitForExistence(timeout: 20), "Dates must be drafted from the address")
        sleep(1)
        capture("N3-draft-top")
        // Drag from the Council label, not the map, which would take the gesture.
        let councilLabel = app.staticTexts["Council"].firstMatch
        let top = app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.27))
        councilLabel.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).press(forDuration: 0.05, thenDragTo: top, withVelocity: .slow, thenHoldForDuration: 0.3)
        sleep(3)
        capture("N3-address-draft")
        // The plan's shot: the schedule editor with the drafted dates and where they came from.
        let review = app.buttons["Review bin schedule"].firstMatch
        XCTAssertTrue(review.waitForExistence(timeout: 5))
        review.tap()
        XCTAssertTrue(app.navigationBars["Your bin schedule"].waitForExistence(timeout: 5))
        sleep(2)
        capture("N3-editor-draft")
    }

    func testCaptureStoreScreenshots() throws {
        XCTAssertTrue(app.buttons["Get Started"].waitForExistence(timeout: 10))
        app.buttons["Get Started"].tap()
        XCTAssertTrue(app.buttons["Set up manually"].waitForExistence(timeout: 5))
        app.buttons["Set up manually"].tap()
        XCTAssertTrue(app.navigationBars["Your bin schedule"].waitForExistence(timeout: 5))

        // Editor screenshot: the intro, rubbish and the start of recycling.
        sleep(1)
        capture("03-schedule-editor")

        // On iPad the editor is a centred form sheet whose picker popovers XCUITest cannot drive
        // reliably, so the iPad set keeps the default schedule and skips the food scraps capture.
        if UIDevice.current.userInterfaceIdiom != .pad {
            // Rubbish stays weekly and recycling fortnightly (the defaults); food scraps becomes
            // fortnightly on the other week.
            // The form is lazy, so the rows are found by position under the Food Scraps toggle.
            let foodScrapsToggle = app.switches["Food Scraps"]
            reveal(foodScrapsToggle)
            let foodScrapsFrequency = try XCTUnwrap(firstControl(below: foodScrapsToggle,
                in: app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", "Frequency, "))))
            // On iPad the editor is a centred sheet whose bottom edge clips a row that is only just
            // hittable, and the frequency popover is still animating when its items first exist. Bring
            // the next row inside first, wait before choosing, and confirm the choice took.
            if let dayRow = firstControl(below: foodScrapsToggle,
                in: app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", "Collection day, "))) {
                reveal(dayRow)
            }
            reveal(foodScrapsFrequency)
            for attempt in 1...3 {
                if !app.buttons["Fortnightly"].exists { foodScrapsFrequency.tap() }
                let fortnightly = app.buttons["Fortnightly"]
                XCTAssertTrue(fortnightly.waitForExistence(timeout: 3), "The frequency menu must open")
                sleep(1)
                fortnightly.tap()
                if waitUntil(foodScrapsFrequency, matches: "label == %@", "Frequency, Fortnightly") { break }
                XCTAssertLessThan(attempt, 3, "Choosing Fortnightly must change the Food Scraps frequency")
            }
            // The Next collection picker appears once the frequency menu has closed; wait for a second
            // segmented control (recycling already has one) before locating the one under Food Scraps.
            XCTAssertTrue(app.segmentedControls.element(boundBy: 1).waitForExistence(timeout: 5),
                          "Food Scraps must show a Next collection picker once fortnightly")
            reveal(foodScrapsToggle)
            let foodScrapsNextDate = try XCTUnwrap(firstControl(below: foodScrapsToggle, in: app.segmentedControls))
            reveal(foodScrapsNextDate)
            foodScrapsNextDate.buttons.element(boundBy: 1).tap()
            sleep(1)
            capture("03b-schedule-editor-food-scraps")
        }

        let confirmation = app.switches["These dates look right"]
        reveal(confirmation.switches.firstMatch)
        confirmation.switches.firstMatch.tap()
        XCTAssertTrue(app.navigationBars["Your bin schedule"].buttons["Save"].isEnabled)
        app.navigationBars["Your bin schedule"].buttons["Save"].tap()
        chooseCouncil()
        app.buttons["Continue"].tap()
        XCTAssertTrue(app.staticTexts["Set Up Reminders"].waitForExistence(timeout: 5))
        reveal(app.buttons["finishSetup"])
        app.buttons["finishSetup"].tap()

        let springboard = XCUIApplication(bundleIdentifier: "com.apple.springboard")
        let allow = springboard.buttons["Allow"]
        XCTAssertTrue(allow.waitForExistence(timeout: 10), "The notification permission alert must appear")
        allow.tap()

        XCTAssertTrue(app.staticTexts["You're set"].waitForExistence(timeout: 15))
        sleep(1)
        capture("02-setup-complete")
        app.buttons["Done"].firstMatch.tap()

        XCTAssertTrue(tab("Today").waitForExistence(timeout: 10))
        let remindersOn = app.descendants(matching: .any).matching(NSPredicate(format: "label BEGINSWITH %@", "Reminders on")).firstMatch
        XCTAssertTrue(remindersOn.waitForExistence(timeout: 20), "Reminders must be scheduled")
        sleep(1)
        capture("01-today")

        tab("Schedule").tap()
        let nextCollections = app.staticTexts["Next collections"]
        XCTAssertTrue(nextCollections.waitForExistence(timeout: 5))
        sleep(1)
        capture("04-schedule")
        reveal(nextCollections)
        // Bring the rows under the label into view as well.
        let start = app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.7))
        let end = app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.7))
            .withOffset(CGVector(dx: 0, dy: -max(0, nextCollections.frame.minY - app.frame.height * 0.2)))
        start.press(forDuration: 0.05, thenDragTo: end, withVelocity: .slow, thenHoldForDuration: 0.3)
        sleep(1)
        capture("04b-schedule-next-collections")

        openGuide()
        XCTAssertTrue(guideHeading("Rubbish").waitForExistence(timeout: 5))
        sleep(1)
        capture("06-guide")
        app.swipeLeft()
        let secondPage = app.descendants(matching: .any).matching(NSPredicate(format: "label BEGINSWITH %@", "Recycling, page 2")).firstMatch
        XCTAssertTrue(secondPage.waitForExistence(timeout: 5), "Swiping left must turn to the second bin")
        sleep(1)
        capture("06b-guide-second-bin")

        closeGuide()
        tab("Today").tap()
        let settings = app.buttons["Settings"].firstMatch
        XCTAssertTrue(settings.waitForExistence(timeout: 5))
        settings.tap()
        XCTAssertTrue(app.navigationBars["Settings"].waitForExistence(timeout: 5))
        sleep(1)
        capture("07-settings")
        app.navigationBars["Settings"].buttons["Done"].tap()
    }

    /// Listing captures that need a set-up app: run this after testCaptureStoreScreenshots on the
    /// same simulator without uninstalling. Rolls the bins to the kerb, undoes it, then captures
    /// Today and the Guide in the dark appearance before restoring light.
    func testCaptureExtraScreenshots() throws {
        XCTAssertTrue(tab("Today").waitForExistence(timeout: 10))
        let stage = app.descendants(matching: .any).matching(NSPredicate(format: "label ENDSWITH %@", " bins")).firstMatch
        XCTAssertTrue(stage.waitForExistence(timeout: 10), "Today must show the household's bins")
        let from = stage.coordinate(withNormalizedOffset: CGVector(dx: 0.3, dy: 0.6))
        let to = stage.coordinate(withNormalizedOffset: CGVector(dx: 0.95, dy: 0.6))
        from.press(forDuration: 0.1, thenDragTo: to, withVelocity: .default, thenHoldForDuration: 0.1)
        let done = app.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS %@", "Done for tonight")).firstMatch
        XCTAssertTrue(done.waitForExistence(timeout: 5), "The swipe must roll the bins to the kerb")
        sleep(2)
        capture("01b-today-at-kerb")
        app.buttons["Undo"].firstMatch.tap()
        let back = app.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS %@", "Out tonight")).firstMatch
        XCTAssertTrue(back.waitForExistence(timeout: 5), "Undo must bring the bins back")

        XCUIDevice.shared.appearance = .dark
        sleep(5) // iPad takes several seconds to re-render the whole screen
        capture("01c-today-dark")
        openGuide()
        XCTAssertTrue(guideHeading("Rubbish").waitForExistence(timeout: 5))
        sleep(1)
        capture("06c-guide-dark")
        XCUIDevice.shared.appearance = .light
        sleep(1)
        closeGuide()
        tab("Today").tap()
    }

    /// The Guide lives behind the Sort tab's list since 2.0: Sort, Find it in the list, Bin guide.
    private func openGuide() {
        tab("Sort").tap()
        let list = app.buttons["Find it in the list"].firstMatch
        XCTAssertTrue(list.waitForExistence(timeout: 5))
        list.tap()
        let guide = app.buttons["Bin guide"].firstMatch
        XCTAssertTrue(guide.waitForExistence(timeout: 5))
        guide.tap()
    }

    /// Back out of the Guide and close the list sheet so the tab bar is reachable again.
    private func closeGuide() {
        app.navigationBars["Bin guide"].buttons.element(boundBy: 0).tap()
        let done = app.buttons["Done"].firstMatch
        XCTAssertTrue(done.waitForExistence(timeout: 5))
        done.tap()
    }

    /// The large bin name heading a Guide page.
    private func guideHeading(_ bin: String) -> XCUIElement {
        app.descendants(matching: .any).matching(NSPredicate(format: "label == %@ AND elementType != %d", bin, XCUIElement.ElementType.button.rawValue)).firstMatch
    }

    /// Continue needs a council; the manual flow picks Auckland Council through the picker's search.
    private func chooseCouncil(_ name: String = "Auckland Council") {
        let council = app.buttons["Council"].firstMatch
        reveal(council)
        council.tap()
        XCTAssertTrue(app.navigationBars["Choose your council"].waitForExistence(timeout: 5))
        let search = app.searchFields.firstMatch
        XCTAssertTrue(search.waitForExistence(timeout: 5))
        search.tap()
        search.typeText("Auckland")
        let row = app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", name)).firstMatch
        XCTAssertTrue(row.waitForExistence(timeout: 5))
        row.tap()
        XCTAssertTrue(app.buttons["Continue"].waitForExistence(timeout: 5))
        XCTAssertEqual(council.value as? String, name)
    }

    /// iPhone uses a bottom tab bar; iPad shows the tabs in the top bar, outside any tab bar element.
    private func tab(_ name: String) -> XCUIElement {
        let bottom = app.tabBars.buttons[name]
        if bottom.exists { return bottom }
        let candidates = app.buttons.matching(identifier: name).allElementsBoundByIndex
        return candidates.first(where: { $0.isHittable }) ?? app.buttons[name].firstMatch
    }

    private func firstControl(below anchor: XCUIElement, in query: XCUIElementQuery) -> XCUIElement? {
        query.allElementsBoundByIndex
            .filter { $0.frame.minY >= anchor.frame.maxY }
            .min { $0.frame.minY < $1.frame.minY }
    }

    /// Scrolls so the control becomes hittable. Drags are anchored just below the frontmost
    /// navigation bar: on iPad the editor is a centred form sheet, so screen-relative swipes miss it.
    private func reveal(_ element: XCUIElement, upward: Bool = true) {
        let bar = app.navigationBars.allElementsBoundByIndex.last(where: { $0.isHittable && $0.frame.height > 0 })
        let origin = app.coordinate(withNormalizedOffset: .zero)
        for _ in 0..<24 {
            if element.isHittable { return }
            let scrollUp: Bool
            if let bar, element.exists, element.frame.height > 0 {
                scrollUp = element.frame.midY > bar.frame.maxY + 220
            } else if element.exists, element.frame.height > 0 {
                scrollUp = element.frame.midY > app.frame.midY
            } else {
                scrollUp = upward
            }
            let (from, to): (XCUICoordinate, XCUICoordinate)
            if let bar {
                let x = bar.frame.midX
                let near = origin.withOffset(CGVector(dx: x, dy: bar.frame.maxY + 80))
                let far = origin.withOffset(CGVector(dx: x, dy: bar.frame.maxY + 480))
                (from, to) = scrollUp ? (far, near) : (near, far)
            } else {
                from = app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: scrollUp ? 0.72 : 0.32))
                to = app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: scrollUp ? 0.42 : 0.62))
            }
            from.press(forDuration: 0.05, thenDragTo: to, withVelocity: .slow, thenHoldForDuration: 0.1)
        }
        capture("unreachable-control")
        let hierarchy = XCTAttachment(string: app.debugDescription)
        hierarchy.name = "unreachable-control-hierarchy"
        hierarchy.lifetime = .keepAlways
        add(hierarchy)
        XCTAssertTrue(element.isHittable, "Control must remain reachable: \(element)")
    }

    /// Waits until the element satisfies the predicate, without registering an expectation on the test.
    private func waitUntil(_ element: XCUIElement, matches format: String, _ value: String, timeout: TimeInterval = 3) -> Bool {
        let expectation = XCTNSPredicateExpectation(predicate: NSPredicate(format: format, value), object: element)
        return XCTWaiter().wait(for: [expectation], timeout: timeout) == .completed
    }

    private func capture(_ name: String) {
        let attachment = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }
}
