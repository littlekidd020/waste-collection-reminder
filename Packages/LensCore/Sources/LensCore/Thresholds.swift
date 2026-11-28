import Foundation

/// Every number that decides when recognition speaks, with its basis. The embedding model's rule was measured on
/// 199 real Commons photographs (`Tools/model/REPORT.md`, "Confidence rule"); the frame counts were not measured on
/// a moving camera. `lens-eval score` on a real photo set is how they should be tuned.
enum Thresholds {
    // MARK: Embedding recogniser

    /// The load-time known-answer check: the bundled reference picture's embedding must match the one computed on
    /// the Mac (Core ML, CPU only) at least this closely. The 8-bit model against full precision measured 0.9965 mean,
    /// 0.957 minimum over 2,755 photos; the same input on another compute unit should land far above 0.98. A
    /// Simulator that returns nonsense lands far below it.
    static let referenceCosine = 0.98
    /// Probabilities under this are not passed on as guesses: with a logit scale of 50, anything below 1 % is noise.
    static let embeddingMinimumGuess = 0.01

    // MARK: Stock Vision classifier

    /// Vision's own operating points, checked with `hasMinimumRecall(0, forPrecision:)`. The prototype found that
    /// Vision's raw confidence means little on its own (the white cup read as `thermos` 0.80), so a label counts
    /// only at one of these points.
    static let precisionPoints: [Float] = [0.95, 0.9, 0.8, 0.7, 0.5]
    /// The lowest point at which a label may name a thing at all. The prototype's sorter spoke at 0.5.
    static let speakPrecision: Float = 0.5
    /// A label that meets 0.8 or better counts in full; one that meets only 0.5 or 0.7 is discounted by
    /// `weakPrecisionWeight`. The prototype's sorter needed 0.8 to be sure.
    static let surePrecision: Float = 0.8
    static let weakPrecisionWeight = 0.6
    /// A broad label (`bottle`, `fruit`, `cup`) stands for several things; it counts for this much of a thing's own
    /// label, so that `banana` beats `fruit` on the same crop.
    static let broadLabelWeight = 0.8
    /// The stock recogniser classifies the crop around the lifted foreground thing, padded by this share of its
    /// longer side (the prototype's 15 %). Classifying the whole frame described the bench, not the thing.
    static let cropPadding = 0.15
    /// A guess below this score is dropped. A label can meet Vision's 0.5 point at a confidence of 0.02 (`liquid`
    /// on the bag, `tableware` on a cup); such guesses only cluttered the candidates.
    static let minimumGuess = 0.1
    /// Guesses handed to the tracker per frame.
    static let guessesPerFrame = 5

    // MARK: Tracker

    /// Frames older than this are forgotten. At three to five readings a second this keeps six to ten frames: room
    /// for the `unsureSteadyFrames` readings at three a second, and enough to outvote one stray frame.
    static let window: TimeInterval = 2.0
    /// The view counts as steady when the last this-many frames all saw something. `.sure` can come this early.
    static let steadyFrames = 3
    /// `.unsure` waits longer than `.sure`: the last this-many frames must all have seen something, with the current
    /// leader among each frame's guesses, before the tracker gives up and offers candidates. Until then it keeps
    /// searching, so a person still settling the phone is not stopped by "Not sure". Six readings is about two
    /// seconds at three a second. A judgement, not measured on a moving camera.
    static let unsureSteadyFrames = 6
    /// ... and the leader was among each frame's top three in at least this many of them.
    static let leaderPresence = 2
    /// Two empty frames in a row (nothing in view) clear the votes: the thing has gone.
    static let emptyFramesToReset = 2
    /// A gap longer than this between frames (the app paused the camera) clears the votes.
    static let maxGap: TimeInterval = 1.0
    /// A candidate is one of the leading candidates when its votes are at least this share of the leader's.
    static let candidateShare = 0.5
    /// One candidate clearly leads when it has at least this many times the votes of the next.
    static let clearLeadRatio = 2.0
    /// The leader's running average probability over the window must reach this before `.sure`. Rule: the lowest of
    /// 0.70, 0.75, 0.80, 0.85, 0.90 at which at least 95 % of sure answers have the right bin.
    /// Measured 15 November 2026 (`lens-eval score --curve`, 228 Commons photos, 147-thing table after the 2c prompt
    /// pass, held frames): 0.70 answered 42 % with 93.8 % right bin (6 wrong); 0.75 answered 39 % (88) with 95.5 %
    /// right bin (4 wrong); 0.80 95.8 %; 0.85 96.7 %; 0.90 97.8 % on 20 %. Two of those wrong answers are label errors
    /// in the set (disposable cutlery filed as cutlery); with them relabelled, 0.70 gives 95.8 % and 0.75 gives 97.7 %.
    /// 0.75 was kept: it meets the rule on the set as given. The prompts were adjusted after seeing these photos, so
    /// this is not an independent measurement. Averaging over frames
    /// makes it harder to reach, not easier: a wobble lowers the average.
    /// The same number applies when the leading candidates (within `candidateShare` of the leader) all get the same
    /// verdict: their averages together must reach it.
    static let sureConfidence = 0.75
    /// The most candidates `.unsure` offers: the top three, whatever their share.
    static let unsureCandidates = 3
}
