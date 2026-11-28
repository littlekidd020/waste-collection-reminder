# Brief: the Sort tab (camera and interface)

You are building the Sort tab of Bin Day NZ in the app target. First read, in this order:
1. `<scratch>/lens/SPEC.md` (shared spec and rules for everyone; `<scratch>` is defined there).
2. `Packages/LensCore/Sources/LensCore/LensAPI.swift`, `LensEngine.swift`, `LensLog.swift` in the repo (`/Users/kexinli/My Drive/AI Projects/waste collection reminder`). This is the whole contract with the engine.
3. The app as it stands: `BinDayNZ/App/ContentView.swift` (tabs), `BinDayNZ/Design/` (Palette, Kit, LidSphere, BinProp), `BinDayNZ/Models/BinType.swift`, `BinGuide.swift`, `Council.swift`, `BinDayNZ/Views/Guide/`, `Views/Settings/SettingsView.swift`, `Views/Info/PrivacyView.swift`, `App/DebugSeed.swift`, `Services/LanguageManager.swift`, `BinDayNZUITests/`.
4. The prototype you are making real: `docs/design/round-seven-2026-11-14/prototypes/lens/NOTES.md`, its `Sources/Direction/Views/Viewfinder.swift`, `LensStyle.swift`, `Model/Motion.swift`, and the stills `docs/design/round-seven-2026-11-14/shots/r7-lens-find.jpg`, `-split`, `-nobin`, `-ask`. Port the loupe, the outline, the verdict type, the ports and the motion. Leave the staging behind (the timber bench, the scripted fingertip, the baked data).

Another engineer is building the engine inside `Packages/LensCore` at the same time. The package in the repo always compiles and its public API is frozen, but its catalogue will grow from five placeholder things to about a hundred while you work. **Never edit anything under `Packages/`.** Write nothing that depends on particular catalogue ids outside tests and debug fixtures, and in those use `glass-jar`, `ceramic-mug`, `mobile-phone`, `banana-skin` and `clear-plastic`, which will keep existing.

## What you own
- New: `BinDayNZ/Views/Sort/**`, `BinDayNZ/Services/CameraFeed.swift`, `BinDayNZ/App/LensDebug.swift`, `BinDayNZ/DebugSamples/**`, `BinDayNZTests/SortTests.swift`, `BinDayNZUITests/SortUITests.swift`.
- Edits: `BinDayNZ/App/ContentView.swift` (tabs only), `BinDayNZ/Info.plist` (camera usage text), `project.yml` (package dependency, debug-only samples), `BinDayNZ/Views/Info/PrivacyView.swift` and `docs/privacy-policy.md` (a camera section), `BinDayNZ/Views/Settings/SettingsView.swift` (removing saved data also clears the sorted log), and the smallest possible fixes to existing UI tests that the tab change breaks.
- `project.yml` and `StoreScreenshotUITests.swift` already hold the owner's uncommitted release edits. Add to them; do not rewrite or revert them. After changing `project.yml` run `xcodegen generate`.

## The build

### Tabs
Today, **Sort** (`camera.viewfinder`, in the middle), Schedule. The Guide tab goes; the Guide's pages are reached from Sort's list. A reminder that used to open the Guide (tab index 2 in `binDayOpenTab`) now selects Sort and opens the list. Today is not touched.

### The camera
`CameraFeed`: an `AVCaptureSession` on the back wide camera with a video data output, a preview layer in a `UIViewRepresentable`, a torch toggle where the device has one, and frames delivered upright (`videoRotationAngle`) at no more than about three a second to the recogniser, dropping frames while one is being read. Run the session only while the Sort tab is on screen, the app is active and permission is granted; stop it otherwise, so the camera indicator goes out. Handle interruption and failure by falling back to the list state.
- The recogniser is given **the square of the frame under the ring**. With upright buffers and an aspect-fill preview, compute that square from the view size, the buffer size and the ring's rectangle. Get this mapping right and cover it with a unit test: it decides what the model sees.
- When a reading locks, freeze: draw the captured frame yourself with the same aspect-fill geometry, so the picture does not jump, and pause the feed's analysis until the thing is sorted or dismissed.
- The Simulator has no camera. None of this can be run there, so write it carefully, keep it small, and say plainly in your notes that it is untested on a device.

### Frame sources
Put the feed behind a small protocol so debug builds can swap in `-LensSample` stills (see the spec's launch flags). The sample pictures are the prototype's five bench photographs (find them under `<scratch>/r7/lens/`, the files the bake tool read) with the prototype's baked cut-outs and outlines (`docs/design/round-seven-2026-11-14/prototypes/lens/Baked/`). Put them in `BinDayNZ/DebugSamples/` and keep them out of release builds (`EXCLUDED_SOURCE_FILE_NAMES` for the Release configuration in `project.yml`). They are generated pictures used only to drive the interface in the Simulator; label them so in code.

### The pipeline (in a `@Observable` model, testable without a camera)
frame under the ring, then `recognizer.read`, then `tracker.add`, then on `.sure` ask the engine for the outcome, and on `.unsure` show candidates. On a lock, ask the segmenter for a cut-out around the ring's centre; when it returns nil (always, in the Simulator, unless the debug sample supplies a baked one) the interface still works: the ring itself takes the bin's light. Tapping the ring means "look now".

### The states
Build every state in the spec's table. Layout, top to bottom, on the live states:
- **Top bar** (Liquid Glass): the council's name in a capsule at the left; at the right a list button and, where there is a torch, a torch button. Use `GlassEffectContainer` and the app's `GlassCircleButton` idiom.
- **The ring**: a Liquid Glass ring about 250 pt across (`min(width - 96, 300)`; up to 340 on iPad), centred about two fifths of the way down. Hunting: faint, breathing slowly. Locked: it springs on (response 0.46, damping 0.66) with a short flash and takes the lid colour of the bin as light. If there is a cut-out, its outline draws on in the lid colour in about 0.38 s (2.5 pt line, a dark hairline beneath, a soft glow), as in the prototype.
- **Hint** under the ring while hunting: "Hold one thing in the ring."
- **The verdict zone**, lower third, over a scrim. Its first line starts at the same height in every state. In order:
  1. the thing's name as a small tracked uppercase label (`kerbLabel` style in white), with a small glass "Not this?" button at the trailing edge;
  2. the bin's name, 44 pt bold (`kerbFont(44, .bold)`); for a split, two rows at 30 pt, each with its part's name; for no bin, "No bin";
  3. one sentence at 17 pt;
  4. the rule line at 13 pt in a quieter white: the rule's text and its source's title. Tapping it opens the source's page in the app's `SafariView` when it has a URL.
- **The ports**: one glass capsule per stream the household has, on one line at one size, each with its name (`BinType.displayName`). Only the matching port is lit, in its lid colour (`BinType.lidTone`), and it is a button: tapping it sorts the thing. If the household has more than three streams and they do not fit, let the row scroll sideways rather than shrink below a readable size.
- **The tray** for no bin: a glass card at the trailing side above the ports, labelled with the drop-off's name. Tapping it sorts the thing; if the drop-off has a link, offer "Where?".
- **Asking**: the question at 30 pt bold, then Yes and No as two glass buttons. No port is lit.
- **Unsure**: "Not sure about this one." at 30 pt bold, up to three candidate chips with the things' names, and "Find it in the list".
- **Sorting**: flick the cut-out (or the ring's contents when there is no cut-out) toward its port, or tap the port. It lifts, shrinks along an arc, tips into the port, the port pulses and the camera goes live again. A split sends a second small token for the other part 120 ms later. Follow the prototype's motion table and haptics (`.sensoryFeedback`); with Reduce Motion use short fades.
- Text over a camera can sit on anything, including a white bench. The scrim under the verdict zone and the top bar must keep white text at 4.5:1 or better; dim the frozen frame a little when a verdict shows.
- The Sort tab is dark by nature. Give its subtree a dark colour scheme and a dark tab bar (`toolbarColorScheme(.dark, for: .tabBar)`) without changing the rest of the app, and check the status bar stays legible.

### Intro, denied, unavailable
On the app's linen ground (`LinenGround`), in both appearances: one hero (the glass ring with a `camera.viewfinder` glyph), a 44 pt title "What bin?", two sentences ("Point your camera at something you are throwing away. Bin Day names its bin under your council's rules." and "Pictures are read on your iPhone and never leave it."), one primary button (`KerbPrimaryButtonLabel`: "Turn on the camera", or "Open Settings" when denied) and one quiet button, "Find it in the list". When the engine's recogniser is not usable, go straight to the unavailable state.

### The list (a sheet)
A `NavigationStack` in the app's form style (`kerbFormRows`, `kerbFormGround`, `KerbSectionHeader`): a search field; "Last sorted" (up to five entries from `LensLog`, with their cut-out pictures) when there are any; the catalogue grouped by `LensGroup`, each row showing the thing's name and a `LidSphere` for where it goes; a row that opens the existing `GuideView` ("Bin guide"). A thing's page shows the same verdict as the camera does: bin name large, the sentence, the rule line and source, both parts for a split, and the question inline when one is needed. Search uses `LensEngine.search` in the app's current language.

### The household and the log
- `LensHousehold` from the profile: the council's `services` plus the bin types in the household's schedule, mapped by raw value (skip `inorganic`); rubbish and recycling when there is nothing to go on. Unit-test the mapping.
- One `LensLog` in Application Support, written when a thing is sorted (stream or nil, and the cut-out when there is one). "Remove saved data" in Settings clears it too.

### Privacy
`NSCameraUsageDescription`: "Bin Day NZ uses the camera to recognise an item and name its bin. Pictures are read on your iPhone and are not saved or shared." Add a short camera section to `PrivacyView` and to `docs/privacy-policy.md`: frames are read on the device, never saved or sent; a small cut-out of each sorted thing is kept on the device and removed by "Remove saved data".

### Strings
Every user-facing string goes through `L("…")` with a literal English key. Do not add them to the string catalog yourself. Instead keep `<scratch>/lens/strings-ui.en.json` up to date: `{ "English key": { "comment": "where it appears and what it means" } }` for every new key, so a translator can add the four other languages with `scripts/add-strings.py`. Text that comes from the engine is already localised: `text.string(LensLanguage(code: LanguageManager.shared.currentCode))`.

### Accessibility
VoiceOver: a label and hint for the viewfinder ("Double tap to look now"); announce a verdict when it arrives (the thing, the bin, the sentence, any second part); ports and the tray are buttons with clear labels; the candidates and the list are fully reachable. Dynamic Type through `kerbFont`, with the verdict zone able to scroll at accessibility sizes. Reduce Motion as above. Hit targets at least 44 pt.

## Proving it
- `xcodebuild` for the `BinDayNZ` scheme on `R7 Lens`, derived data in `<scratch>/lens/dd-ui`: no errors, and no new warnings in your files.
- `BinDayNZTests` all pass, including your `SortTests` (household mapping, crop geometry, the model's state machine driven by a fake recogniser).
- `SortUITests` pass on `R7 Lens` using `-BinDaySeedSample` with `-LensFixture` and `-LensState`: found, split, no bin, asking and answering, unsure and picking a candidate, sorting by tapping a port, the list and its search, a thing's page, the Guide from the list, intro, denied.
- Stills of every state in `<scratch>/lens/shots/` (`sort-<state>.png`), and of the intro and the list in light and dark. Look at each one yourself and fix what a careful designer would not accept: clipped text, text over the ring, glass on glass, anything off the screen, the first line of the verdict not being the first thing read.
- `<scratch>/lens/NOTES-ui.md`: what is real, what is debug-only staging, what you tested and how, what is untested (the camera, the cut-out on a device), and anything you compromised.

## Report back (under 400 words)
What builds and passes, with the commands and counts; what is untested; what you changed outside your new files; anything in the contract you had to work around.
