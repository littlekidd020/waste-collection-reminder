import XCTest
@testable import LensCore

final class TrackerTests: XCTestCase {
    let engine = LensEngine.shared
    let household = LensHousehold(streams: [.rubbish, .recycling, .glass, .foodScraps])

    func frame(_ guesses: [(String, Double)]) -> LensFrameReading {
        LensFrameReading(guesses: guesses.map { LensGuess(item: engine.item(id: $0.0)!, confidence: $0.1) }, nothingInView: false)
    }
    let nothing = LensFrameReading(guesses: [], nothingInView: true)

    /// Feeds frames four a second and returns every reading.
    func run(_ frames: [LensFrameReading], tracker: inout LensTracker, start: Double = 0) -> [LensReading] {
        frames.enumerated().map { tracker.add($0.element, at: start + Double($0.offset) * 0.25) }
    }

    func testSearchesUntilTheViewIsSteady() {
        var tracker = engine.makeTracker(household: household)
        let readings = run(Array(repeating: frame([("glass-jar", 0.8)]), count: 3), tracker: &tracker)
        XCTAssertEqual(readings[0], .searching)
        XCTAssertEqual(readings[1], .searching)
        XCTAssertEqual(readings[2], .sure(engine.item(id: "glass-jar")!))
    }

    func testOneClearLeaderIsSure() {
        var tracker = engine.makeTracker(household: household)
        let readings = run(Array(repeating: frame([("glass-jar", 0.8), ("takeaway-container", 0.2)]), count: 4), tracker: &tracker)
        XCTAssertEqual(readings.last, .sure(engine.item(id: "glass-jar")!))
    }

    func testCloseCandidatesWithDifferentVerdictsAreUnsure() {
        var tracker = engine.makeTracker(household: household)
        let readings = run(Array(repeating: frame([("glass-jar", 0.6), ("takeaway-container", 0.55), ("ceramic-mug", 0.5), ("mobile-phone", 0.45)]), count: 6), tracker: &tracker)
        guard case .unsure(let items) = readings.last else { return XCTFail("\(String(describing: readings.last))") }
        XCTAssertEqual(items.map(\.id), ["glass-jar", "takeaway-container", "ceramic-mug"])
    }

    func testCloseCandidatesWithTheSameVerdictAreSure() {
        var tracker = engine.makeTracker(household: household)
        let readings = run(Array(repeating: frame([("banana-skin", 0.6), ("fruit-scraps", 0.55)]), count: 4), tracker: &tracker)
        XCTAssertEqual(readings.last, .sure(engine.item(id: "banana-skin")!))
    }

    func testAgreementDependsOnTheHousehold() {
        // Wine bottle and glass jar agree only without a glass stream? Both go to glass or both to recycling, with
        // a lid to the same drop-off, so they agree everywhere. A drink can and a beer bottle agree only without glass.
        let frames = Array(repeating: frame([("beer-bottle", 0.6), ("drink-can", 0.55)]), count: 6)
        var withGlass = engine.makeTracker(household: household)
        guard case .unsure = run(frames, tracker: &withGlass).last else { return XCTFail("glass and cans should disagree") }
        var withoutGlass = engine.makeTracker(household: LensHousehold(streams: [.rubbish, .recycling]))
        // The bottle has a cap part and the can has none, so they still disagree.
        guard case .unsure = run(frames, tracker: &withoutGlass).last else { return XCTFail("a cap makes a different verdict") }
        var jars = engine.makeTracker(household: household)
        XCTAssertEqual(run(Array(repeating: frame([("glass-jar", 0.6), ("wine-bottle", 0.55)]), count: 4), tracker: &jars).last,
                       .sure(engine.item(id: "glass-jar")!))
    }

    func testWeakEvidenceIsUnsureNotSure() {
        var tracker = engine.makeTracker(household: household)
        let readings = run(Array(repeating: frame([("glass-jar", 0.2)]), count: 6), tracker: &tracker)
        XCTAssertEqual(readings.last, .unsure([engine.item(id: "glass-jar")!]))
    }

    func testAMovingViewKeepsSearching() {
        var tracker = engine.makeTracker(household: household)
        let readings = run([frame([("glass-jar", 0.8)]), frame([("ceramic-mug", 0.8)]), frame([("mobile-phone", 0.8)]), frame([("banana-skin", 0.8)])], tracker: &tracker)
        XCTAssertEqual(readings, [.searching, .searching, .searching, .searching])
    }

    func testOneStrayFrameIsOutvoted() {
        var tracker = engine.makeTracker(household: household)
        // Sure needs a running mean of 0.75, so a stray frame costs the leader a fifth of its mean here: a strong
        // leader (0.95) survives it, a middling one (0.9) would not.
        let jar = frame([("glass-jar", 0.95)])
        let readings = run([jar, jar, frame([("ceramic-mug", 0.8)]), jar, jar], tracker: &tracker)
        XCTAssertEqual(readings.last, .sure(engine.item(id: "glass-jar")!))
    }

    func testNothingInViewClearsTheVotes() {
        var tracker = engine.makeTracker(household: household)
        let jar = frame([("glass-jar", 0.8)])
        _ = run([jar, jar, jar], tracker: &tracker)
        let readings = run([nothing, nothing, frame([("ceramic-mug", 0.8)]), frame([("ceramic-mug", 0.8)])], tracker: &tracker, start: 1)
        XCTAssertEqual(readings, [.searching, .searching, .searching, .searching])
        XCTAssertEqual(tracker.add(frame([("ceramic-mug", 0.8)]), at: 2), .sure(engine.item(id: "ceramic-mug")!))
    }

    func testAPauseClearsTheVotes() {
        var tracker = engine.makeTracker(household: household)
        let jar = frame([("glass-jar", 0.8)])
        _ = run([jar, jar], tracker: &tracker)
        XCTAssertEqual(tracker.add(jar, at: 5), .searching)
    }

    func testOldFramesDropOut() {
        var tracker = engine.makeTracker(household: household)
        // A mug for two seconds, then a jar: within the window the jar takes over.
        let mug = frame([("ceramic-mug", 0.9)]), jar = frame([("glass-jar", 0.9)])
        let readings = run(Array(repeating: mug, count: 8) + Array(repeating: jar, count: 10), tracker: &tracker)
        XCTAssertEqual(readings[7], .sure(engine.item(id: "ceramic-mug")!))
        XCTAssertEqual(readings.last, .sure(engine.item(id: "glass-jar")!))
    }

    func testAWobbleBetweenTwoThingsNeverReachesSure() {
        var tracker = engine.makeTracker(household: household)
        let jar = frame([("glass-jar", 0.9)]), phone = frame([("mobile-phone", 0.9)])
        let readings = run(Array(repeating: [jar, phone], count: 5).flatMap { $0 }, tracker: &tracker)
        for reading in readings { if case .sure = reading { XCTFail("a wobble read as sure") } }
    }

    /// Feeds frames three a second, as the app does.
    func runAtThree(_ frames: [LensFrameReading], tracker: inout LensTracker) -> [LensReading] {
        frames.enumerated().map { tracker.add($0.element, at: Double($0.offset) / 3) }
    }
    var ambiguous: LensFrameReading { frame([("glass-jar", 0.45), ("takeaway-container", 0.4), ("ceramic-mug", 0.1)]) }

    func testSureComesAfterThreeSteadyConfidentFrames() {
        var tracker = engine.makeTracker(household: household)
        let readings = runAtThree(Array(repeating: frame([("glass-jar", 0.9)]), count: 3), tracker: &tracker)
        XCTAssertEqual(readings, [.searching, .searching, .sure(engine.item(id: "glass-jar")!)])
    }

    func testUnsureWaitsForSixSteadyFrames() {
        var tracker = engine.makeTracker(household: household)
        let readings = runAtThree(Array(repeating: ambiguous, count: 6), tracker: &tracker)
        XCTAssertEqual(Array(readings.prefix(5)), Array(repeating: .searching, count: 5), "not unsure at three to five ambiguous frames")
        guard case .unsure(let items) = readings[5] else { return XCTFail("unsure at six: \(readings[5])") }
        XCTAssertEqual(items.map(\.id), ["glass-jar", "takeaway-container", "ceramic-mug"])
    }

    func testABreakRestartsTheUnsureCount() {
        var tracker = engine.makeTracker(household: household)
        // Four ambiguous frames, one that misses the leader, then five more: the run since the break is five, so
        // still searching; the sixth after the break gives unsure.
        let other = frame([("mobile-phone", 0.5)])
        let readings = runAtThree(Array(repeating: ambiguous, count: 4) + [other] + Array(repeating: ambiguous, count: 6), tracker: &tracker)
        for reading in readings.prefix(10) { if case .unsure = reading { XCTFail("unsure before six unbroken frames") } }
        guard case .unsure = readings[10] else { return XCTFail("unsure at six after the break: \(readings[10])") }
    }

    func testResetStartsOver() {
        var tracker = engine.makeTracker(household: household)
        let jar = frame([("glass-jar", 0.8)])
        _ = run([jar, jar, jar], tracker: &tracker)
        tracker.reset()
        XCTAssertEqual(tracker.add(jar, at: 1), .searching)
    }
}
