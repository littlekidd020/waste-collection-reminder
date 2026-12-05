import XCTest

/// The Sort tab driven by its debug launch flags: a bundled sample picture stands in for the camera
/// and `-LensFixture` locks onto a catalogue thing, so every state can be reached in the Simulator.
/// The catalogue is still growing, so the tests check states and controls, not catalogue wording.
/// The ids are the debug fixtures that keep existing: banana-skin goes in a bin, glass-jar has two
/// parts, mobile-phone goes in no bin and clear-plastic asks a question.
final class SortUITests: XCTestCase {
    private var app: XCUIApplication!

    override func setUpWithError() throws {
        continueAfterFailure = false
        app = XCUIApplication()
    }

    private func launch(_ flags: String...) {
        app.launchArguments = ["-AppleLanguages", "(en)", "-AppleLocale", "en_NZ", "-BinDaySeedSample"] + flags
        app.launch()
    }

    private func element(_ id: String) -> XCUIElement {
        app.descendants(matching: .any).matching(identifier: id).firstMatch
    }

    private var hint: XCUIElement { app.staticTexts["Hold one thing in the ring."].firstMatch }

    /// The ports that are lit, which are the only enabled ones.
    private var litPorts: [XCUIElement] {
        app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'port-' AND enabled == true")).allElementsBoundByIndex
    }

    func testFoundThenSortByTappingThePort() {
        launch("-LensFixture", "banana-skin")
        XCTAssertTrue(element("sortBin").waitForExistence(timeout: 10))
        XCTAssertTrue(element("sortThing").exists, "the thing's name shows with the verdict")
        XCTAssertTrue(element("sortSentence").exists)
        XCTAssertTrue(app.buttons["Not this?"].exists)
        XCTAssertEqual(litPorts.count, 1, "only the matching port is lit and a button")
        litPorts[0].tap()
        XCTAssertTrue(hint.waitForExistence(timeout: 5), "after sorting the camera looks again")
    }

    func testSplitShowsTwoParts() {
        launch("-LensFixture", "glass-jar")
        XCTAssertTrue(element("sortBin").waitForExistence(timeout: 10))
        XCTAssertEqual(app.descendants(matching: .any).matching(identifier: "sortBin").count, 2, "a row per part")
        let lit = litPorts
        XCTAssertGreaterThanOrEqual(lit.count + (element("sortTray").exists ? 1 : 0), 1)
        if let port = lit.first { port.tap() } else { element("sortTray").tap() }
        XCTAssertTrue(hint.waitForExistence(timeout: 5))
    }

    func testNoBinUsesTheTray() {
        launch("-LensFixture", "mobile-phone")
        XCTAssertTrue(app.staticTexts["No bin"].waitForExistence(timeout: 10))
        XCTAssertTrue(litPorts.isEmpty, "no port is lit for a thing no bin takes")
        let tray = element("sortTray")
        XCTAssertTrue(tray.exists)
        tray.tap()
        XCTAssertTrue(hint.waitForExistence(timeout: 5))
    }

    func testAskingThenAnswering() {
        launch("-LensFixture", "clear-plastic")
        XCTAssertTrue(element("sortQuestion").waitForExistence(timeout: 10))
        XCTAssertTrue(litPorts.isEmpty, "no port is lit while asking")
        // the rules may need more than one answer; each answer leads on until there is a verdict
        for _ in 0..<4 where !element("sortBin").exists {
            app.buttons["Yes"].firstMatch.tap()
            _ = element("sortBin").waitForExistence(timeout: 2)
        }
        XCTAssertTrue(element("sortBin").exists, "the answers give a verdict")
        XCTAssertFalse(element("sortQuestion").exists)
    }

    func testUnsureThenPickingACandidate() {
        launch("-LensState", "unsure")
        XCTAssertTrue(app.staticTexts["Not sure about this one."].waitForExistence(timeout: 10))
        XCTAssertTrue(app.buttons["Find it in the list"].exists)
        let candidates = app.buttons.matching(identifier: "sortCandidate")
        XCTAssertTrue(candidates.firstMatch.exists)
        XCTAssertLessThanOrEqual(candidates.count, 3)
        candidates.element(boundBy: 1).tap()
        XCTAssertTrue(element("sortBin").waitForExistence(timeout: 5) || element("sortQuestion").exists)
    }

    func testLookAgainFromAVerdict() {
        launch("-LensFixture", "banana-skin")
        XCTAssertTrue(element("sortBin").waitForExistence(timeout: 10))
        let again = app.buttons["Look again"].firstMatch
        XCTAssertTrue(again.exists, "a verdict offers Look again beside Not this?")
        XCTAssertTrue(again.isHittable)
        snapshot("look-again-verdict")
        again.tap()
        // the fixture locks straight back on, so the verdict returns after a fresh look
        XCTAssertTrue(element("sortBin").waitForExistence(timeout: 5))
    }

    func testLookAgainFromUnsure() {
        launch("-LensState", "unsure")
        XCTAssertTrue(app.staticTexts["Not sure about this one."].waitForExistence(timeout: 10))
        XCTAssertFalse(app.buttons["Back"].exists, "Back is only for after Not this?")
        let again = app.buttons["Look again"].firstMatch
        XCTAssertTrue(again.exists)
        snapshot("look-again-unsure")
        again.tap()
        XCTAssertTrue(hint.waitForExistence(timeout: 5), "the camera looks again")
        XCTAssertFalse(app.staticTexts["Not sure about this one."].exists)
    }

    private func snapshot(_ name: String) {
        let shot = XCTAttachment(screenshot: app.screenshot())
        shot.name = name
        shot.lifetime = .keepAlways
        add(shot)
    }

    func testNotThisWithNoOtherGuessesOpensTheList() {
        launch("-LensFixture", "banana-skin")
        XCTAssertTrue(app.buttons["Not this?"].waitForExistence(timeout: 10))
        app.buttons["Not this?"].tap()
        XCTAssertTrue(app.searchFields.firstMatch.waitForExistence(timeout: 5))
    }

    func testListSearchAndAThingsPage() {
        launch("-LensFixture", "glass-jar")
        let list = app.buttons["Find it in the list"].firstMatch
        XCTAssertTrue(list.waitForExistence(timeout: 10))
        let thing = element("sortThing")
        XCTAssertTrue(thing.waitForExistence(timeout: 5))
        let name = thing.label
        list.tap()
        let search = app.searchFields.firstMatch
        XCTAssertTrue(search.waitForExistence(timeout: 5))
        let rowsBefore = app.cells.count
        search.tap()
        search.typeText(name)
        let row = app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", name + ",")).firstMatch
        XCTAssertTrue(row.waitForExistence(timeout: 5))
        XCTAssertLessThan(app.cells.count, rowsBefore, "search narrows the list")
        row.tap()
        XCTAssertTrue(element("itemBin").waitForExistence(timeout: 5), "a thing's page shows the verdict")
        XCTAssertEqual(app.descendants(matching: .any).matching(identifier: "itemBin").count, 2, "both parts of a split")
    }

    func testThingsPageAsksInline() {
        launch("-LensFixture", "clear-plastic")
        let thing = element("sortThing")
        XCTAssertTrue(thing.waitForExistence(timeout: 10))
        let name = thing.label
        app.buttons["Find it in the list"].firstMatch.tap()
        let search = app.searchFields.firstMatch
        XCTAssertTrue(search.waitForExistence(timeout: 5))
        search.tap()
        search.typeText(name)
        let row = app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", name + ",")).firstMatch
        XCTAssertTrue(row.waitForExistence(timeout: 5))
        row.tap()
        XCTAssertTrue(element("itemQuestion").waitForExistence(timeout: 5))
        // the rules may need more than one answer; each answer leads on until there is a verdict
        for _ in 0..<4 where !element("itemBin").exists {
            app.buttons["itemNo"].tap()
            _ = element("itemBin").waitForExistence(timeout: 2)
        }
        XCTAssertTrue(element("itemBin").exists)
    }

    func testGuideFromTheList() {
        launch("-LensState", "unavailable")
        let list = app.buttons["Find it in the list"].firstMatch
        XCTAssertTrue(list.waitForExistence(timeout: 10))
        list.tap()
        let guide = app.buttons["Bin guide"].firstMatch
        XCTAssertTrue(guide.waitForExistence(timeout: 5))
        guide.tap()
        XCTAssertTrue(app.navigationBars["Bin guide"].waitForExistence(timeout: 5))
        let page = app.descendants(matching: .any).matching(NSPredicate(format: "label BEGINSWITH %@", "Rubbish, page 1")).firstMatch
        XCTAssertTrue(page.waitForExistence(timeout: 5), "the Guide's first page")
    }

    func testIntro() {
        launch("-LensState", "intro")
        XCTAssertTrue(app.staticTexts["What bin?"].waitForExistence(timeout: 10))
        XCTAssertTrue(app.buttons["Turn on the camera"].exists)
        XCTAssertTrue(app.buttons["Find it in the list"].exists)
    }

    func testDenied() {
        launch("-LensState", "denied")
        XCTAssertTrue(app.staticTexts["What bin?"].waitForExistence(timeout: 10))
        XCTAssertTrue(app.buttons["Open Settings"].exists)
        XCTAssertTrue(app.buttons["Find it in the list"].exists)
    }

    func testViewfinderIsAButtonThatLooksNow() {
        launch("-LensState", "looking")
        let viewfinder = app.buttons["Viewfinder"]
        XCTAssertTrue(viewfinder.waitForExistence(timeout: 10))
        XCTAssertTrue(hint.exists)
        viewfinder.tap()
        XCTAssertTrue(hint.exists, "with nothing to read, the ring keeps looking")
    }

    func testAcknowledgementsListTheModelLicences() {
        launch()
        let settings = app.buttons["Settings"].firstMatch
        XCTAssertTrue(settings.waitForExistence(timeout: 10))
        settings.tap()
        XCTAssertTrue(app.navigationBars["Settings"].waitForExistence(timeout: 5))
        let row = app.buttons["Acknowledgements"]
        for _ in 0..<12 where !row.isHittable { app.swipeUp() }
        row.tap()
        XCTAssertTrue(app.navigationBars["Acknowledgements"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts["licenceText"].firstMatch.waitForExistence(timeout: 5))
        // the list is lazy, so only the first licence's text is on screen; the page is kept for review
        let shot = XCTAttachment(screenshot: app.screenshot())
        shot.name = "acknowledgements"
        shot.lifetime = .keepAlways
        add(shot)
    }

    /// No debug state: the tab loads the real recogniser off the main actor, shows "Getting ready…"
    /// meanwhile, then lands on a usable state (the Simulator has no camera, so the list route).
    func testRealRouteLoadsThenOffersTheList() {
        launch()
        let sort = app.tabBars.buttons["Sort"].exists ? app.tabBars.buttons["Sort"] : app.buttons["Sort"].firstMatch
        XCTAssertTrue(sort.waitForExistence(timeout: 10))
        sort.tap()
        XCTAssertTrue(app.staticTexts["What bin?"].waitForExistence(timeout: 30))
        XCTAssertTrue(app.buttons["Find it in the list"].exists)
        XCTAssertFalse(app.descendants(matching: .any)["sortLoading"].exists)
    }
}
