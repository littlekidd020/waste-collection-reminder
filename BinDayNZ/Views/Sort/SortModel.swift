import AVFoundation
import CoreGraphics
import Foundation
import LensCore
import Observation

// MARK: - Geometry

/// Where things are on the screen and in the frame. The preview fills the screen the way
/// `AVLayerVideoGravity.resizeAspectFill` does, so one transform maps frame pixels to points.
enum SortGeometry {
    struct Fill: Equatable {
        /// Points per frame pixel.
        let scale: CGFloat
        /// Where the frame's top-left corner lands in the view (negative when cropped).
        let offset: CGPoint
        let buffer: CGSize

        func view(fromBuffer p: CGPoint) -> CGPoint { CGPoint(x: offset.x + p.x * scale, y: offset.y + p.y * scale) }
        func buffer(fromView p: CGPoint) -> CGPoint { CGPoint(x: (p.x - offset.x) / scale, y: (p.y - offset.y) / scale) }
        func view(fromUnit p: CGPoint) -> CGPoint { view(fromBuffer: CGPoint(x: p.x * buffer.width, y: p.y * buffer.height)) }
        func view(fromUnit r: CGRect) -> CGRect {
            let a = view(fromUnit: r.origin)
            return CGRect(x: a.x, y: a.y, width: r.width * buffer.width * scale, height: r.height * buffer.height * scale)
        }
        /// The frame drawn into the view.
        var drawnRect: CGRect { CGRect(origin: offset, size: CGSize(width: buffer.width * scale, height: buffer.height * scale)) }
    }

    /// Aspect fill of an upright frame into a view.
    static func fill(view: CGSize, buffer: CGSize) -> Fill {
        guard buffer.width > 0, buffer.height > 0 else { return Fill(scale: 1, offset: .zero, buffer: buffer) }
        let scale = max(view.width / buffer.width, view.height / buffer.height)
        return Fill(scale: scale,
                    offset: CGPoint(x: (view.width - buffer.width * scale) / 2, y: (view.height - buffer.height * scale) / 2),
                    buffer: buffer)
    }

    /// The ring: about two fifths of the way down, `min(width - 96, 300)` across (340 on a wide screen),
    /// smaller on a short screen so the verdict keeps its room.
    static func ring(in view: CGSize, wide: Bool) -> CGRect {
        let diameter = max(160, min(view.width - 96, wide ? 340 : 300, view.height * 0.36))
        let centre = CGPoint(x: view.width / 2, y: view.height * 0.385)
        return CGRect(x: centre.x - diameter / 2, y: centre.y - diameter / 2, width: diameter, height: diameter)
    }

    /// The square of the frame under the ring, in frame pixels: what the recogniser is given.
    /// Clamped inside the frame, staying square.
    static func crop(view: CGSize, buffer: CGSize, ring: CGRect) -> CGRect {
        let fill = fill(view: view, buffer: buffer)
        let centre = fill.buffer(fromView: CGPoint(x: ring.midX, y: ring.midY))
        let side = min(ring.width / fill.scale, buffer.width, buffer.height)
        let x = min(max(centre.x - side / 2, 0), buffer.width - side)
        let y = min(max(centre.y - side / 2, 0), buffer.height - side)
        return CGRect(x: x, y: y, width: side, height: side).integral.intersection(CGRect(origin: .zero, size: buffer))
    }

    /// The ring's centre in the frame's unit space (origin top left), for the segmenter.
    static func unitCentre(view: CGSize, buffer: CGSize, ring: CGRect) -> CGPoint {
        let p = fill(view: view, buffer: buffer).buffer(fromView: CGPoint(x: ring.midX, y: ring.midY))
        return CGPoint(x: min(max(p.x / buffer.width, 0), 1), y: min(max(p.y / buffer.height, 0), 1))
    }
}

// MARK: - Household

enum SortHousehold {
    /// The kerbside streams a household has: the council's services plus the bins in its schedule.
    /// Inorganic is booked, not kerbside, so it is left out. Rubbish and recycling when there is nothing to go on.
    static func make(services: [BinType], scheduled: [BinType]) -> LensHousehold {
        let streams = Set((services + scheduled).compactMap { $0 == .inorganic ? nil : LensStream(rawValue: $0.rawValue) })
        return LensHousehold(streams: streams.isEmpty ? [.rubbish, .recycling] : streams)
    }

    @MainActor static func make(profile: UserProfile?) -> LensHousehold {
        guard let profile else { return make(services: [], scheduled: []) }
        let council = DataService.shared.council(for: profile)
        let zone = DataService.shared.zone(for: profile)
        return make(services: council?.services ?? [], scheduled: zone?.schedules.map(\.binType) ?? [])
    }

    /// The ports, in the app's usual bin order.
    static func ports(_ household: LensHousehold) -> [LensStream] {
        LensStream.allCases.filter(household.streams.contains)
    }
}

// MARK: - Tracking

/// Adds up frame readings. `LensTracker` in the app; a script in tests.
protocol SortTracking {
    mutating func add(_ frame: LensFrameReading, at seconds: TimeInterval) -> LensReading
    mutating func reset()
}

extension LensTracker: SortTracking {}

// MARK: - The model

/// The Sort tab's pipeline and state, testable without a camera: frame under the ring, recogniser,
/// tracker, then the engine's outcome for this household.
@MainActor
@Observable
final class SortModel {
    enum Unavailable: Equatable { case noCamera, noRecognizer, interrupted, failed }

    enum Phase: Equatable {
        case intro, denied, unavailable(Unavailable)
        /// Camera live, the ring hunting.
        case looking
        /// A thing is held: see `lock` for found, split, no bin or asking.
        case locked
        /// Steady but not confident, or "Not this?": `candidates` and the list.
        case unsure
    }

    /// The states of the spec's table that hang off a lock.
    enum Display: Equatable { case found, split, noBin, asking }

    struct Lock: Equatable {
        var item: LensItem
        var outcome: LensOutcome
        var answers: [String: Bool] = [:]
        var cutout: LensCutout?
        /// Bumped on every new lock, so views can tell one lock from the next.
        var serial: Int

        var verdict: LensVerdict? { if case .verdict(let v) = outcome { return v } else { return nil } }
        var question: LensQuestion? { if case .question(let q) = outcome { return q } else { return nil } }

        static func == (a: Lock, b: Lock) -> Bool {
            a.item == b.item && a.outcome == b.outcome && a.answers == b.answers && a.serial == b.serial && (a.cutout == nil) == (b.cutout == nil)
        }
    }

    private(set) var phase: Phase
    private(set) var lock: Lock?
    private(set) var candidates: [LensItem] = []
    /// True when the candidates came from "Not this?" rather than an unsure reading.
    private(set) var correcting = false
    /// The reading "Not this?" set aside, so "Back" can return to it.
    private(set) var setAside: Lock?
    /// The frame held still while a reading is shown.
    private(set) var frozen: CGImage?
    /// The square under the ring of the frozen frame: what flies when there is no cut-out.
    private(set) var ringImage: CGImage?
    /// Bumped when a frame is held, for the lock's haptic.
    private(set) var holdCount = 0
    let household: LensHousehold
    let ports: [LensStream]

    /// Set by the view: the full-screen size and the ring's rectangle in it.
    var viewSize: CGSize = .zero
    var ring: CGRect = .zero

    let engine: LensEngine
    private let recognizer: any LensRecognizing
    private let segmenter: any LensSegmenting
    private var tracker: any SortTracking
    private let log: LensLog?
    private let clock: () -> TimeInterval
    /// Debug: lock onto this thing on the next frame instead of reading it.
    private let fixture: LensItem?
    private var fixturePending: Bool
    /// Debug: hold the first frame as unsure with these candidates.
    private var forcedUnsure: [LensItem]?
    private var lastGuesses: [LensItem] = []
    private var serial = 0

    init(engine: LensEngine = .shared,
         household: LensHousehold,
         recognizer: any LensRecognizing,
         segmenter: any LensSegmenting,
         tracker: (any SortTracking)? = nil,
         log: LensLog?,
         phase: Phase,
         fixture: LensItem? = nil,
         forcedUnsure: [LensItem]? = nil,
         clock: @escaping () -> TimeInterval = { ProcessInfo.processInfo.systemUptime }) {
        self.engine = engine
        self.household = household
        self.ports = SortHousehold.ports(household)
        self.recognizer = recognizer
        self.segmenter = segmenter
        self.tracker = tracker ?? engine.makeTracker(household: household)
        self.log = log
        self.phase = phase
        self.fixture = fixture
        self.fixturePending = fixture != nil
        self.forcedUnsure = forcedUnsure
        self.clock = clock
    }

    /// Where the tab starts, before anything is read.
    static func initialPhase(hasCamera: Bool, recognizerUsable: Bool, authorization: AVAuthorizationStatus) -> Phase {
        guard recognizerUsable else { return .unavailable(.noRecognizer) }
        guard hasCamera else { return .unavailable(.noCamera) }
        switch authorization {
        case .notDetermined: return .intro
        case .denied, .restricted: return .denied
        case .authorized: return .looking
        @unknown default: return .denied
        }
    }

    /// True on the states that show the camera picture.
    var isLive: Bool { phase == .looking || phase == .locked || phase == .unsure }

    var display: Display? {
        guard phase == .locked, let lock else { return nil }
        if lock.question != nil { return .asking }
        guard let verdict = lock.verdict else { return nil }
        if verdict.isNoBin { return .noBin }
        return verdict.isSplit ? .split : .found
    }

    // MARK: Permission

    func requestCamera() async {
        let granted = await AVCaptureDevice.requestAccess(for: .video)
        phase = granted ? .looking : .denied
    }

    // MARK: The pipeline

    /// One frame from the source. Ignored unless the ring is hunting.
    func receive(_ frame: CGImage) async {
        guard phase == .looking, viewSize.width > 0 else { return }
        let size = CGSize(width: frame.width, height: frame.height)
        let cropRect = SortGeometry.crop(view: viewSize, buffer: size, ring: ring)
        guard let crop = frame.cropping(to: cropRect) else { return }

        if let forced = forcedUnsure {
            forcedUnsure = nil
            hold(frame, crop: crop)
            candidates = forced
            phase = .unsure
            return
        }
        if fixturePending, let fixture {
            fixturePending = false
            hold(frame, crop: crop)
            lockOn(fixture, frame: frame)
            return
        }

        let reading: LensFrameReading
        do { reading = try await recognizer.read(crop) } catch { return }
        guard phase == .looking else { return }
        if !reading.guesses.isEmpty { lastGuesses = reading.guesses.map(\.item) }
        switch tracker.add(reading, at: clock()) {
        case .searching:
            break
        case .sure(let item):
            hold(frame, crop: crop)
            lockOn(item, frame: frame)
        case .unsure(let items):
            hold(frame, crop: crop)
            candidates = Array(items.prefix(3))
            correcting = false
            phase = .unsure
        }
    }

    private func hold(_ frame: CGImage, crop: CGImage) {
        frozen = frame
        ringImage = crop
        holdCount += 1
    }

    private func lockOn(_ item: LensItem, frame: CGImage) {
        serial += 1
        setAside = nil
        let lock = Lock(item: item, outcome: engine.outcome(for: item, household: household), serial: serial)
        self.lock = lock
        candidates = []
        correcting = false
        phase = .locked
        let centre = SortGeometry.unitCentre(view: viewSize, buffer: CGSize(width: frame.width, height: frame.height), ring: ring)
        let segmenter = segmenter
        let serial = serial
        Task {
            let cutout = await segmenter.cutout(in: frame, around: centre)
            guard let cutout else { return }
            // the reading may have been set aside by "Not this?" while the cut-out was made
            if self.lock?.serial == serial { self.lock?.cutout = cutout }
            else if self.setAside?.serial == serial { self.setAside?.cutout = cutout }
        }
    }

    // MARK: Answers and corrections

    func answer(_ yes: Bool) {
        guard var lock, let question = lock.question else { return }
        lock.answers[question.id] = yes
        lock.outcome = engine.outcome(for: lock.item, household: household, answers: lock.answers)
        self.lock = lock
    }

    /// "Not this?": the other things the recogniser saw, over the same frame. False when there are
    /// none to offer, so the caller opens the list instead.
    @discardableResult
    func notThis() -> Bool {
        let current = lock?.item
        let others = lastGuesses.filter { $0 != current }
        guard !others.isEmpty else { return false }
        candidates = Array(others.prefix(3))
        correcting = true
        setAside = lock
        lock = nil
        phase = .unsure
        return true
    }

    /// "Back" after "Not this?": the reading that was set aside, as it was.
    func back() {
        guard phase == .unsure, correcting, let setAside else { return }
        lock = setAside
        self.setAside = nil
        candidates = []
        correcting = false
        phase = .locked
    }

    /// True while there is something to drop and look again for: a reading or a choice on screen.
    var canLookAgain: Bool { phase == .locked || phase == .unsure }

    /// A candidate chosen from the unsure state.
    func choose(_ item: LensItem) {
        guard let frozen else { return }
        lockOn(item, frame: frozen)
    }

    // MARK: Looking again

    /// Tapping the ring: drop whatever is held and read the next frame now.
    func lookNow() {
        if fixture != nil { fixturePending = true }
        resume()
    }

    /// Back to hunting, with nothing held.
    func resume() {
        lock = nil
        setAside = nil
        candidates = []
        correcting = false
        frozen = nil
        ringImage = nil
        tracker.reset()
        if isLive || phase == .unavailable(.interrupted) { phase = .looking }
    }

    /// The thing has gone into its bin or onto the tray: log it and look again.
    func sorted() {
        guard let lock, let verdict = lock.verdict else { return }
        log?.add(itemID: lock.item.id, stream: verdict.parts.first?.destination.stream, cutout: lock.cutout?.image)
        fixturePending = false
        resume()
    }

    // MARK: The camera's own events

    func interrupted(_ started: Bool) {
        if started {
            guard isLive else { return }
            lock = nil; candidates = []; frozen = nil; ringImage = nil
            phase = .unavailable(.interrupted)
        } else if phase == .unavailable(.interrupted) {
            resume()
        }
    }

    func failed() {
        lock = nil; candidates = []; frozen = nil; ringImage = nil
        phase = .unavailable(.failed)
    }

    /// Coming back to the tab or the app: try the camera again after an interruption or a failure.
    /// The camera is stopped in both, so it can't report that it is free again by itself; if the
    /// cause remains it falls back once more. Permission and a missing camera are left alone.
    func retryCamera() {
        guard phase == .unavailable(.interrupted) || phase == .unavailable(.failed) else { return }
        resume()
        phase = .looking
    }

    // MARK: Debug

    /// Sets a phase directly, for forced stills.
    func force(_ phase: Phase) { self.phase = phase }
}
