# Sort tab (interface and camera): notes

## What is real
- **Tabs**: Today, Sort (`camera.viewfinder`, middle), Schedule. The Guide tab is gone; `GuideView` is reached from Sort's list ("Bin guide", near the top). A reminder carrying the old Guide index (2) selects Sort and opens the list.
- **Pipeline** (`Views/Sort/SortModel.swift`, `@Observable`, no camera needed): frame, square under the ring (`SortGeometry.crop`), `recognizer.read`, tracker (`LensTracker` behind a small `SortTracking` protocol so tests can script it), then `engine.outcome`. `.unsure` shows up to three candidates. On a lock the frame is held (drawn with the same aspect fill as the preview), analysis pauses, and the segmenter is asked for a cut-out around the ring's centre; nil is fine (the ring takes the bin's light). Questions are answered in place and chains of questions work. "Not this?" offers the recogniser's other guesses, or opens the list when there are none. Tap the ring to look now. Sorting writes `LensLog` (Application Support/SortLog) and looks again.
- **States**: intro, denied, unavailable (no camera / no usable recogniser / interrupted / failed), looking, found, split, no bin, asking, unsure, all built.
- **Camera** (`Services/CameraFeed.swift`): `AVCaptureSession` (`.hd1920x1080`), back wide camera, BGRA video data output, `RotationCoordinator` for upright frames and preview, frames throttled to about 3 a second and dropped while one is read (`AsyncStream`, newest-1 buffer), preview layer with aspect fill, torch, interruption and runtime error handling. It runs only while Sort is selected, the scene is active, permission is granted and the list is not covering it.
- **Motion**: ring breathes while hunting, springs on (0.46 / 0.66) with a flash and takes the lid colour; outline draws in 0.38 s (2.5 pt line, dark hairline, glow, second loop 80 ms later, per-part colours when outline count equals part count); verdict lines arrive 55 ms apart; flights follow the prototype's closed-form arc with its wake; a split's second part flies as a small token 120 ms later; ports pulse on arrival. Haptics through `.sensoryFeedback`. Reduce Motion: fades, no flights.
- **List**: search (`LensEngine.search`, current language), Last sorted (up to five, with cut-outs), Bin guide, catalogue by group with lid spheres; a thing's page shows the same verdict with rule and source and asks inline.
- **Privacy**: `NSCameraUsageDescription`, a Camera section in `PrivacyView` and `docs/privacy-policy.md`, and Remove saved data clears the log.

## Debug-only staging
- `BinDayNZ/DebugSamples/`: the five round seven bench photographs (generated with Codex gpt-image-2) cropped to 1080 x 1920 frames, and the baked Vision cut-outs/outlines moved into each frame's unit space (`<scratch>/lens/tools/make-samples.py`). The jar's body and lid are one cut-out with two outlines. Excluded from Release with `EXCLUDED_SOURCE_FILE_NAMES = lens-sample*`.
- `App/LensDebug.swift`: `-LensSample`, `-LensFixture` (locks without reading, over the matching sample), `-LensState intro|denied|unavailable|unsure|looking` (`looking` is an addition for stills), `-LensOpenList` (addition, for list stills), `-LensSelfTest` (prints recogniser, catalogue size and every thing's outcome for the household; the contract has no engine self-test call, so this is the app's own). Debug flags open straight onto the Sort tab.
- The sample segmenter returns the baked cut-out; the "fixture recogniser" is never asked.

## Tested, and how
- `xcodebuild build` on R7 Lens (derived data `<scratch>/lens/dd-ui`): no errors, no warnings in new files.
- `BinDayNZTests`: 81 run, 2 skipped (existing), 0 failures; `SortTests` 20 (household mapping, crop geometry on both axes and at the edges, initial phase, state machine with a fake recogniser and scripted tracker, fixture, log, interruption).
- `SortUITests`: 12 passing on R7 Lens. Written against states and identifiers, not catalogue wording, because the catalogue changed under me (the mug now asks "Is it whole and still usable?", the jar's lid is now "no bin", clear plastic asks two questions).
- `OnboardingFlowUITests` after the change: 9 run, 4 pass (including both journeys that now reach the Guide through Sort), 5 fail: the accessibility audits on Today and Schedule (contrast "nearly passed", Dynamic Type, hit region on a Schedule calendar day button, and "Next collections" not found in the description audit). They audit screens I did not touch; I could not run a baseline without reverting, so "unrelated" is likely, not proven.
- Existing UI tests: `tab("Guide")` replaced by `openGuide()` / `closeGuide()` helpers in `OnboardingFlowUITests` and `StoreScreenshotUITests` (only those lines and the helpers added).
- Stills in `<scratch>/lens/shots/`.

## Untested
- **The camera has never run.** No device was available: the session, rotation, frame conversion, torch, interruption handling, the preview/held-frame alignment on a real sensor and the camera indicator going out are all unverified.
- The cut-out and outline on a device (the engine's segmenter returned nil in the Simulator; only the baked sample was drawn).
- Real recognition: the engine's recogniser reports `isUsable == false` in the Simulator, so without a fixture the tab shows "unavailable".
- VoiceOver announcements and Dynamic Type at accessibility sizes were wired but not walked through; haptics cannot be felt in the Simulator.

## Fix round one (15 Nov)
- Camera: data output now takes the preview angle (`FrameRotation.dataOutputAngle`, unit tested) and observes `videoRotationAngleForHorizonLevelPreview`; continuation behind `OSAllocatedUnfairLock`; preset falls back to `.high`; `FrameGate.setPaused` stops conversion unless the model is hunting. ALL STILL NEED A DEVICE.
- Ring has an `outlined` state (thin neutral line) whenever a cut-out outline is drawn.
- Unlit ports: own ButtonStyle (plain style dimmed disabled labels to 3.28:1); now about 8:1 measured.
- Debug flags added: `-LensNoCutout`, `-LensOpenRules`, `-LensOpenItem <id>` (with `-LensOpenList`).
- Baseline (HEAD via git archive): the five OnboardingFlowUITests audits fail there too with the same messages; left alone.

## Compromises
- A split whose second part goes to no bin (the jar's lid now) shows the tray as well as the lit port; the lid's token flies to the tray.
- Settings removal dialogs append a new sentence key ("It also deletes the pictures kept for Last sorted."); the original key is unchanged.
- English `NSCameraUsageDescription` added to `en.lproj/InfoPlist.strings`; other languages still have none. Its wording says pictures are "not saved", while Last sorted keeps a small cut-out: worth rewording.
- New strings are in `strings-ui.en.json` (48 keys), not in the catalog.
- Verdict zone is a ViewThatFits: full rule lines, else a "See the rule" row (opens `SortRuleSheet` with each part's line and `sources(for:partID:answers:)`), else a scrolling compact version (only at large text sizes).
- The ring is `min(width - 96, 300, height * 0.36)`: the height cap keeps the verdict room on short phones.

## Last round (15 Nov)
- Acknowledgements page (`Views/Info/AcknowledgementsView.swift`) from `LensEngine.shared.licences`; licence text reflowed (lines joined per paragraph, "=" rules dropped). Row under Privacy and Help.
- Camera text: "…Pictures are read on your iPhone and never leave it." in Info.plist and en InfoPlist.strings; PrivacyView and the policy say frames are never sent anywhere, cut-outs kept for Last sorted.
- Real recognition stills `shots/real-*.png` (no fixture; cut-outs are still the baked sample cut-outs).
- No-rule things headline "Ask your council" (basis `.noRule`), not "No bin".
- Running BinDayNZTests and SortUITests in one xcodebuild call after an uninstall fails every UI test (the hosted unit tests leave a profile, so the seed never applies). Run SortUITests on its own after an uninstall.
