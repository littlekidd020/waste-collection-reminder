import AVFoundation
import CoreGraphics
import LensCore
import XCTest
@testable import BinDayNZ

/// The Sort tab without a camera: the household, the crop the recogniser reads, and the model's states.
/// Catalogue ids used here are the debug fixtures that will keep existing; the catalogue is still
/// growing, so expectations about where a thing goes are read from the engine, not written in.
@MainActor
final class SortTests: XCTestCase {
    override func setUp() {
        super.setUp()
        LanguageManager.shared.apply("en")
    }

    // MARK: Household

    func testHouseholdJoinsServicesAndScheduleAndSkipsInorganic() {
        let household = SortHousehold.make(services: [.rubbish, .recycling, .inorganic], scheduled: [.foodScraps, .glass])
        XCTAssertEqual(household.streams, [.rubbish, .recycling, .foodScraps, .glass])
    }

    func testHouseholdMapsEveryKerbsideBinByRawValue() {
        let kerbside = BinType.allCases.filter { $0 != .inorganic }
        let household = SortHousehold.make(services: kerbside, scheduled: [])
        XCTAssertEqual(household.streams, Set(LensStream.allCases))
        for bin in kerbside { XCTAssertEqual(LensStream(rawValue: bin.rawValue)?.binType, bin) }
    }

    func testHouseholdWithNothingToGoOnIsRubbishAndRecycling() {
        XCTAssertEqual(SortHousehold.make(services: [], scheduled: []).streams, [.rubbish, .recycling])
        XCTAssertEqual(SortHousehold.make(services: [.inorganic], scheduled: []).streams, [.rubbish, .recycling])
    }

    func testPortsFollowTheAppsBinOrder() {
        let household = LensHousehold(streams: [.foodScraps, .rubbish, .recycling])
        XCTAssertEqual(SortHousehold.ports(household), [.rubbish, .recycling, .foodScraps])
    }

    // MARK: Geometry

    /// iPhone 17 Pro, a portrait 1080 x 1920 frame: the frame fills by height and loses its sides.
    func testCropIsTheSquareOfTheFrameUnderTheRing() {
        let view = CGSize(width: 402, height: 874)
        let buffer = CGSize(width: 1080, height: 1920)
        let ring = SortGeometry.ring(in: view, wide: false)
        XCTAssertEqual(ring.width, 300, accuracy: 0.001)
        XCTAssertEqual(ring.midX, 201, accuracy: 0.001)

        let scale = 874.0 / 1920.0
        let offsetX = (402 - 1080 * scale) / 2
        let crop = SortGeometry.crop(view: view, buffer: buffer, ring: ring)
        XCTAssertEqual(crop.width, crop.height, "the recogniser is given a square")
        XCTAssertEqual(crop.width, 300 / scale, accuracy: 1.5)
        XCTAssertEqual(crop.midX, (ring.midX - offsetX) / scale, accuracy: 1)
        XCTAssertEqual(crop.midY, ring.midY / scale, accuracy: 1)
        XCTAssertEqual(crop.midX, 540, accuracy: 1, "a centred ring reads the middle of the frame")
    }

    /// A landscape-shaped frame in a portrait view fills by height; a wide view fills by width.
    func testCropFollowsAspectFillOnEitherAxis() {
        let buffer = CGSize(width: 1920, height: 1080)
        let view = CGSize(width: 400, height: 800)
        let ring = CGRect(x: 50, y: 100, width: 300, height: 300)
        let scale = 800.0 / 1080.0
        let crop = SortGeometry.crop(view: view, buffer: buffer, ring: ring)
        XCTAssertEqual(crop.width, 300 / scale, accuracy: 1.5)
        XCTAssertEqual(crop.midX, 960, accuracy: 1)
        XCTAssertEqual(crop.midY, 250 / scale, accuracy: 1)

        let wide = CGSize(width: 1000, height: 400)
        let square = CGSize(width: 1000, height: 1000)
        let ring2 = CGRect(x: 400, y: 0, width: 200, height: 200)
        let crop2 = SortGeometry.crop(view: wide, buffer: square, ring: ring2)
        // scale 1, the frame is cut 300 pt top and bottom
        XCTAssertEqual(crop2, CGRect(x: 400, y: 300, width: 200, height: 200))
    }

    func testCropStaysInsideTheFrameAndSquare() {
        let crop = SortGeometry.crop(view: CGSize(width: 400, height: 800), buffer: CGSize(width: 400, height: 800),
                                     ring: CGRect(x: -50, y: -50, width: 300, height: 300))
        XCTAssertEqual(crop, CGRect(x: 0, y: 0, width: 300, height: 300))
    }

    func testFillMapsUnitPointsBackOntoTheView() {
        let fill = SortGeometry.fill(view: CGSize(width: 402, height: 874), buffer: CGSize(width: 1080, height: 1920))
        let centre = fill.view(fromUnit: CGPoint(x: 0.5, y: 0.5))
        XCTAssertEqual(centre.x, 201, accuracy: 0.001)
        XCTAssertEqual(centre.y, 437, accuracy: 0.001)
        let back = fill.buffer(fromView: centre)
        XCTAssertEqual(back.x, 540, accuracy: 0.001)
        XCTAssertEqual(back.y, 960, accuracy: 0.001)
    }

    // MARK: Starting state

    func testFramesTakeThePreviewAngleSnappedToAQuarterTurn() {
        XCTAssertEqual(FrameRotation.dataOutputAngle(preview: 90), 90)
        XCTAssertEqual(FrameRotation.dataOutputAngle(preview: 0), 0)
        XCTAssertEqual(FrameRotation.dataOutputAngle(preview: 270), 270)
        XCTAssertEqual(FrameRotation.dataOutputAngle(preview: 360), 0)
        XCTAssertEqual(FrameRotation.dataOutputAngle(preview: -90), 270)
        XCTAssertEqual(FrameRotation.dataOutputAngle(preview: 88.5), 90)
    }

    func testPausedGateAdmitsNothingUntilResumed() {
        let gate = FrameGate(interval: 0.1)
        XCTAssertTrue(gate.admit(at: 1))
        gate.setPaused(true)
        gate.open()
        XCTAssertFalse(gate.admit(at: 2))
        XCTAssertFalse(gate.admit(at: 3))
        gate.setPaused(false)
        XCTAssertTrue(gate.admit(at: 3.01))
    }

    func testLicencesReflowWithoutLosingWords() {
        let text = "  MIT License\n  Copyright (c) X.\n\n  Permission is hereby\n granted.\n=====\nNext"
        XCTAssertEqual(AcknowledgementsView.reflow(text), "MIT License Copyright (c) X.\n\nPermission is hereby granted.\n\nNext")
        XCTAssertEqual(LensEngine.shared.licences.count, 2)
    }

    func testInitialPhase() {
        XCTAssertEqual(SortModel.initialPhase(hasCamera: true, recognizerUsable: false, authorization: .authorized), .unavailable(.noRecognizer))
        XCTAssertEqual(SortModel.initialPhase(hasCamera: false, recognizerUsable: true, authorization: .authorized), .unavailable(.noCamera))
        XCTAssertEqual(SortModel.initialPhase(hasCamera: true, recognizerUsable: true, authorization: .notDetermined), .intro)
        XCTAssertEqual(SortModel.initialPhase(hasCamera: true, recognizerUsable: true, authorization: .denied), .denied)
        XCTAssertEqual(SortModel.initialPhase(hasCamera: true, recognizerUsable: true, authorization: .restricted), .denied)
        XCTAssertEqual(SortModel.initialPhase(hasCamera: true, recognizerUsable: true, authorization: .authorized), .looking)
    }

    // MARK: The pipeline

    private let household = LensHousehold(streams: [.rubbish, .recycling, .foodScraps])

    private func item(_ id: String) throws -> LensItem { try XCTUnwrap(LensEngine.shared.item(id: id)) }

    private func makeModel(_ readings: [LensReading], guesses: [LensItem] = [], log: LensLog? = nil) -> (SortModel, FakeRecognizer) {
        let recognizer = FakeRecognizer(guesses: guesses)
        let model = SortModel(household: household, recognizer: recognizer, segmenter: NoSegmenter(),
                              tracker: ScriptTracker(readings: readings), log: log, phase: .looking, clock: { 0 })
        model.viewSize = CGSize(width: 402, height: 874)
        model.ring = SortGeometry.ring(in: model.viewSize, wide: false)
        return (model, recognizer)
    }

    func testRecogniserReadsTheRingsSquare() async throws {
        let (model, recognizer) = makeModel([.searching])
        await model.receive(Self.frame)
        let expected = SortGeometry.crop(view: model.viewSize, buffer: CGSize(width: 1080, height: 1920), ring: model.ring)
        XCTAssertEqual(recognizer.sizes, [CGSize(width: expected.width, height: expected.height)])
        XCTAssertEqual(model.phase, .looking)
        XCTAssertNil(model.frozen)
    }

    func testSureReadingLocksAndShowsTheVerdict() async throws {
        // banana-skin goes straight in a bin; the name is kept short for the assertions below
        let mug = try item("banana-skin")
        let (model, _) = makeModel([.searching, .sure(mug)], guesses: [mug])
        await model.receive(Self.frame)
        XCTAssertEqual(model.phase, .looking)
        await model.receive(Self.frame)
        XCTAssertEqual(model.phase, .locked)
        XCTAssertEqual(model.lock?.item, mug)
        XCTAssertEqual(model.display, .found)
        XCTAssertNotNil(model.frozen, "the frame is held while the verdict shows")
        XCTAssertNotNil(model.ringImage)
        // analysis pauses: further frames change nothing
        await model.receive(Self.frame)
        XCTAssertEqual(model.lock?.item, mug)
    }

    func testSplitNoBinAndAskingDisplays() async throws {
        for (id, display) in [("glass-jar", SortModel.Display.split), ("mobile-phone", .noBin), ("clear-plastic", .asking)] {
            let thing = try item(id)
            let (model, _) = makeModel([.sure(thing)])
            await model.receive(Self.frame)
            XCTAssertEqual(model.display, display, id)
        }
    }

    func testAnsweringTheQuestionGivesAVerdict() async throws {
        let (model, _) = makeModel([.sure(try item("clear-plastic"))])
        await model.receive(Self.frame)
        XCTAssertEqual(model.display, .asking)
        model.answer(true)
        XCTAssertNotNil(model.lock?.verdict)
        XCTAssertEqual(model.lock?.answers.count, 1)
        XCTAssertNotEqual(model.display, .asking)
    }

    func testUnsureOffersCandidatesAndAPickLocks() async throws {
        let candidates = [try item("clear-plastic"), try item("glass-jar"), try item("ceramic-mug"), try item("banana-skin")]
        let (model, _) = makeModel([.unsure(candidates)])
        await model.receive(Self.frame)
        XCTAssertEqual(model.phase, .unsure)
        XCTAssertEqual(model.candidates.count, 3, "up to three candidates")
        XCTAssertFalse(model.correcting)
        model.choose(candidates[2])
        XCTAssertEqual(model.phase, .locked)
        XCTAssertEqual(model.lock?.item, candidates[2])
    }

    func testNotThisOffersTheOtherGuesses() async throws {
        let mug = try item("ceramic-mug"), jar = try item("glass-jar")
        let (model, _) = makeModel([.sure(mug)], guesses: [mug, jar])
        await model.receive(Self.frame)
        XCTAssertTrue(model.notThis())
        XCTAssertEqual(model.phase, .unsure)
        XCTAssertTrue(model.correcting)
        XCTAssertEqual(model.candidates, [jar])
    }

    func testBackAfterNotThisReturnsToTheReading() async throws {
        let mug = try item("ceramic-mug"), jar = try item("glass-jar")
        let (model, _) = makeModel([.sure(mug)], guesses: [mug, jar])
        await model.receive(Self.frame)
        let serial = model.lock?.serial
        XCTAssertTrue(model.notThis())
        XCTAssertNotNil(model.setAside)
        model.back()
        XCTAssertEqual(model.phase, .locked)
        XCTAssertEqual(model.lock?.item, mug)
        XCTAssertEqual(model.lock?.serial, serial, "the same reading, not a new one")
        XCTAssertFalse(model.correcting)
        XCTAssertNil(model.setAside)
        XCTAssertTrue(model.candidates.isEmpty)
    }

    func testBackDoesNothingOnAnUnsureReading() async throws {
        let candidates = try ["ceramic-mug", "glass-jar"].map(item)
        let (model, _) = makeModel([.unsure(candidates)])
        await model.receive(Self.frame)
        model.back()
        XCTAssertEqual(model.phase, .unsure, "nothing was set aside")
        XCTAssertNil(model.lock)
    }

    func testChoosingAnotherDropsTheSetAsideReading() async throws {
        let mug = try item("ceramic-mug"), jar = try item("glass-jar")
        let (model, _) = makeModel([.sure(mug)], guesses: [mug, jar])
        await model.receive(Self.frame)
        model.notThis()
        model.choose(jar)
        XCTAssertEqual(model.lock?.item, jar)
        XCTAssertNil(model.setAside)
    }

    func testLookAgainFromNotThisStartsOver() async throws {
        let mug = try item("ceramic-mug"), jar = try item("glass-jar")
        let (model, _) = makeModel([.sure(mug)], guesses: [mug, jar])
        await model.receive(Self.frame)
        XCTAssertTrue(model.canLookAgain)
        model.notThis()
        XCTAssertTrue(model.canLookAgain)
        model.lookNow()
        XCTAssertEqual(model.phase, .looking)
        XCTAssertNil(model.lock)
        XCTAssertNil(model.setAside)
        XCTAssertNil(model.frozen)
        XCTAssertFalse(model.canLookAgain)
    }

    func testNotThisWithNothingElseLeavesTheVerdictForTheList() async throws {
        let mug = try item("ceramic-mug")
        let (model, _) = makeModel([.sure(mug)], guesses: [mug])
        await model.receive(Self.frame)
        XCTAssertFalse(model.notThis())
        XCTAssertEqual(model.phase, .locked)
    }

    func testSortingLogsAndLooksAgain() async throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: folder) }
        let log = LensLog(directory: folder)
        let mug = try item("banana-skin")
        let (model, _) = makeModel([.sure(mug)], log: log)
        await model.receive(Self.frame)
        model.sorted()
        XCTAssertEqual(model.phase, .looking)
        XCTAssertNil(model.lock)
        XCTAssertNil(model.frozen)
        XCTAssertEqual(log.entries.first?.itemID, "banana-skin")
        guard case .verdict(let verdict) = LensEngine.shared.outcome(for: mug, household: household) else { return XCTFail("banana-skin needs no question") }
        XCTAssertEqual(log.entries.first?.stream, verdict.parts.first?.destination.stream)
    }

    func testLookNowDropsWhatIsHeld() async throws {
        let (model, _) = makeModel([.sure(try item("banana-skin"))])
        await model.receive(Self.frame)
        model.lookNow()
        XCTAssertEqual(model.phase, .looking)
        XCTAssertNil(model.lock)
    }

    func testInterruptionFallsBackAndResumes() async throws {
        let (model, _) = makeModel([.searching])
        model.interrupted(true)
        XCTAssertEqual(model.phase, .unavailable(.interrupted))
        model.interrupted(false)
        XCTAssertEqual(model.phase, .looking)
        model.failed()
        XCTAssertEqual(model.phase, .unavailable(.failed))
    }

    /// The stopped camera never says it is free again, so coming back to the tab tries it once more.
    func testComingBackRetriesAnInterruptedOrFailedCamera() async throws {
        let (model, _) = makeModel([.searching])
        model.interrupted(true)
        model.retryCamera()
        XCTAssertEqual(model.phase, .looking)
        model.failed()
        model.retryCamera()
        XCTAssertEqual(model.phase, .looking)
        for phase: SortModel.Phase in [.denied, .intro, .unavailable(.noCamera), .unavailable(.noRecognizer)] {
            model.force(phase)
            model.retryCamera()
            XCTAssertEqual(model.phase, phase)
        }
    }

    func testFixtureLocksWithoutReading() async throws {
        let jar = try item("glass-jar")
        let recognizer = FakeRecognizer(guesses: [])
        let model = SortModel(household: household, recognizer: recognizer, segmenter: NoSegmenter(),
                              tracker: ScriptTracker(readings: []), log: nil, phase: .looking, fixture: jar)
        model.viewSize = CGSize(width: 402, height: 874)
        model.ring = SortGeometry.ring(in: model.viewSize, wide: false)
        await model.receive(Self.frame)
        XCTAssertEqual(model.lock?.item, jar)
        XCTAssertTrue(recognizer.sizes.isEmpty)
    }

    // MARK: Helpers

    static let frame: CGImage = {
        let context = CGContext(data: nil, width: 1080, height: 1920, bitsPerComponent: 8, bytesPerRow: 0,
                                space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        context.setFillColor(CGColor(red: 0.4, green: 0.25, blue: 0.1, alpha: 1))
        context.fill(CGRect(x: 0, y: 0, width: 1080, height: 1920))
        return context.makeImage()!
    }()
}

private final class FakeRecognizer: LensRecognizing, @unchecked Sendable {
    let modelName = "fake"
    let isUsable = true
    let guesses: [LensItem]
    private(set) var sizes: [CGSize] = []

    init(guesses: [LensItem]) { self.guesses = guesses }

    func read(_ image: CGImage) async throws -> LensFrameReading {
        sizes.append(CGSize(width: image.width, height: image.height))
        return LensFrameReading(guesses: guesses.map { LensGuess(item: $0, confidence: 0.9) }, nothingInView: guesses.isEmpty)
    }
}

private final class NoSegmenter: LensSegmenting, @unchecked Sendable {
    func cutout(in image: CGImage, around unitPoint: CGPoint) async -> LensCutout? { nil }
}

/// Answers a script of readings, one per frame, then keeps searching.
private struct ScriptTracker: SortTracking {
    var readings: [LensReading]
    mutating func add(_ frame: LensFrameReading, at seconds: TimeInterval) -> LensReading {
        readings.isEmpty ? .searching : readings.removeFirst()
    }
    mutating func reset() {}
}
