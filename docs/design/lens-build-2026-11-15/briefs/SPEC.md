# Sort (the Lens concept), built into Bin Day NZ

Shared spec for everyone building this. Read it all before you start. Your own brief says which part is yours.

## What we are building
The owner picked the "Lens" concept from round seven: point the phone at a thing you are about to throw away, and the app names its bin under your council's services and New Zealand's national rules, says the one thing to do first, and shows the rule it came from. Until now the app's Guide tab was a list you had to read. This build puts the camera in the middle tab, called **Sort**, and keeps the Guide behind it.

The prototype is in `docs/design/round-seven-2026-11-14/prototypes/lens/` (read `NOTES.md` and look at `docs/design/round-seven-2026-11-14/shots/r7-lens-*.jpg`). It used staged photos of a timber bench and baked Vision output. This build is the real thing: a real camera, a real catalogue, real rules, real recognition, in the shipping app.

## The bar
1. **A wrong answer is worse than no answer.** The app never guesses silently. It always shows the name of the thing it thinks it sees, with a one-tap way to correct it. When it is not sure it says so and offers its best candidates or the list.
2. **Every rule is sourced.** Nothing in the catalogue is invented. Each verdict carries the rule line and source that decided it, and the interface shows them.
3. **The plain instruction leads.** On every state the first thing read is the bin's name and one sentence. The camera picture is the hero; everything the app adds is Liquid Glass and light.
4. **Everything runs on the phone.** No server, no account, no frame leaves the device, no frame is saved. Only a small cut-out of a sorted thing is kept, on the device, and "Remove saved data" clears it.
5. **It works without the camera.** Camera refused, no camera, or recognition unsure: the searchable list gives the same verdicts.
6. **It is the same app.** Kerb's design system (`BinDayNZ/Design/`), its five languages, its accessibility standard and its tests all apply.

## Architecture
```
Packages/LensCore/            Swift package, builds and tests on the Mac and links into the app
  Sources/LensCore/LensAPI.swift     the public surface, already written, frozen
  Sources/LensCore/...               catalogue, rules, recognition, cut-outs, log
BinDayNZ/Views/Sort/          the Sort tab (SwiftUI)
BinDayNZ/Services/Camera...   the camera feed (AVFoundation)
```
- The app target talks to the package only through `LensAPI.swift`, `LensEngine` and `LensLog`. Read `LensAPI.swift` now; it is short and it is the contract. The package currently holds a five-thing placeholder catalogue (`Fixture.swift`) so the interface can be built before the real catalogue lands.
- The package knows nothing about the app. Streams are `LensStream` (raw values equal `BinType` raw values). Text is `LensText`, which carries all five languages itself. The app resolves a language with `LensLanguage(code: LanguageManager.shared.currentCode)`.
- The household's streams come from the app: the council's `services` plus the bin types in the household's schedule, mapped to `LensStream` (skip `inorganic`). With no council and no schedule, use rubbish and recycling.

## The states of the Sort tab
| State | When | What shows |
|---|---|---|
| intro | camera permission not asked yet | what Sort does, "Turn on the camera", "Find it in the list" |
| denied | permission refused or restricted | why, "Open Settings", "Find it in the list" |
| unavailable | no camera, or no usable recogniser | "Find it in the list" |
| looking | camera live | the ring hunting, a one-line hint |
| found | a steady, confident reading | frozen frame, outline or lit ring, the thing's name, the bin, one sentence, the rule line, the matching port lit |
| split | a thing with two parts | two rows, two ports lit |
| no bin | nothing at the kerb takes it | "No bin", one sentence, the drop-off tray |
| asking | the rules need one yes-or-no answer | the question, Yes and No |
| unsure | steady but not confident | "Not sure about this one.", up to three candidates, the list |

From found, split and no bin: flick the thing to its port, or tap the port, and it is logged as sorted and the camera goes live again. "Not this?" beside the thing's name opens the candidates and the list.

## Launch flags (debug builds only)
- `-BinDaySeedSample [council-id]` already exists: seeds a schedule so onboarding is skipped.
- `-LensSample <name>`: use bundled sample photos as the camera feed, so the real pipeline runs in the Simulator, which has no camera. Names: `jar`, `mug`, `phone`, `scraps`, `bag`.
- `-LensFixture <itemID>`: skip recognition and show the outcome for that catalogue thing over the sample photo. For UI tests and stills.
- `-LensState intro|denied|unavailable|unsure`: force a state for stills.
- `-LensSelfTest`: print the engine's self-test to the console and carry on.

## Rules for everyone
- **Do not commit, push, stash, reset or switch branches.** The tree holds the owner's uncommitted 2.0 release work (`project.yml`, `BinDayNZ.xcodeproj`, `CollectionBinRow.swift`, `StoreScreenshotUITests.swift`, docs). Leave those changes intact; build on top of them.
- **Stay in your own files.** Your brief lists them. If you need a change in someone else's, say so in your report instead of making it.
- **Simulators:** use only `R7 Lens` (`26D3BA53-8BCD-46CD-B90A-575E82DCA61A`, iPhone 17 Pro, iOS 26.2). Never touch any other simulator; several belong to the owner. Never type a password or credential anywhere.
- **The project folder is inside Google Drive**, where build databases fail with disk I/O errors. Keep every build product outside it: `swift build --scratch-path <scratch>/lens/spm`, `xcodebuild -derivedDataPath <scratch>/lens/dd-<you>`. `<scratch>` is `/private/tmp/claude-501/-Users-kexinli-My-Drive-AI-Projects-waste-collection-reminder/521332a0-11cb-4a15-bb98-7a413713c2c4/scratchpad`.
- **Never run `rm -rf` on a path held in a shell variable.** A safety check blocks it. Use literal paths, or leave the files.
- **Strings.** `BinDayNZ/Resources/Localizable.xcstrings` is edited only through `scripts/add-strings.py`, never by hand and never re-sorted. `L("…")` takes a string literal only. Catalogue text lives in the package's own JSON, not in the string catalog.
- **Do not download anything** unless your brief says the owner has agreed to that exact download.
- **Honesty.** Name every stand-in. Do not claim a test you did not run. If something does not work, say so; a clear failure report is worth more than a hidden workaround. Do not hard-code a verdict to make a demo pass.
- **Long commands** (builds, tests) take minutes; give them generous timeouts.
- Write for a reader, in plain English, New Zealand spelling in anything the user sees.
