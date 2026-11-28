# Sort (the Lens concept), built into the app: 14 to 15 November 2026

You picked Lens from round seven and asked for it to be built with appropriate models, with a final check on Fable. This folder is the record of that build. The code is in the working tree, uncommitted.

**What Sort does:** the middle tab is now a camera. Point it at something you are throwing away and the app names the bin for your household, says the one thing to do first, and shows the rule and its official source. When it is not sure it says so and offers its best candidates or the list. The old Guide is behind the list button.

**The camera has not been checked on a real iPhone.** The Simulator has no camera, so the camera code was only read. Recognition, speed and cut-outs were checked on the iPhone 12 on 15 November with still pictures, and a release build is on that phone: see "On the iPhone".

## Where things are
| What | Where |
|---|---|
| The engine: catalogue, rules, recognition, cut-outs, log | `Packages/LensCore/` (a Swift package; read its `NOTES.md`) |
| The catalogue | `Packages/LensCore/Sources/LensCore/Resources/catalog.json` |
| The recognition model and its label table | `Packages/LensCore/Sources/LensCore/Model/` (38 MB) |
| How the model was converted and measured | `Packages/LensCore/Tools/model/` (`REPORT.md`, scripts) |
| The Sort tab | `BinDayNZ/Views/Sort/`, `BinDayNZ/Services/CameraFeed.swift` |
| Debug-only sample pictures and launch flags | `BinDayNZ/DebugSamples/`, `BinDayNZ/App/LensDebug.swift` |
| Tests | `Packages/LensCore/Tests/`, `BinDayNZTests/SortTests.swift`, `BinDayNZUITests/SortUITests.swift` |
| This record | `research/`, `briefs/`, `NOTES-ui.md`, `translations/`, `testset/`, `shots/` |

## Who built what
| Work | Model |
|---|---|
| Rules research, model and licence research, test photographs, translation | Sonnet 5.5 |
| Engine, Sort tab, model conversion and measurement | Opus 5.5 |
| Spec and code contract, reviews, rulings on content, the final check | Fable 5.2 |

## The catalogue
- 147 things in 11 groups, 5 yes-or-no questions, 18 drop-offs, 15 sources, 481 strings in five languages.
- 111 things have a sourced verdict. The sources are the Ministry for the Environment's standard materials guidance (re-gazetted 3 September 2026) and its Recycle Right pages, read on 14 November 2026: see `research/nz-rules.md`.
- 36 things are in a last group, "No official rule yet". The app can recognise them and says only "No official rule found for this. Check with your council." They exist so the camera does not force a toothbrush onto the nearest thing it does know.
- Three rulings were made during the build. Each can be reversed in `catalog.json`:
  1. **Sort never contradicts the app's own Guide.** The Ministry sends lids, soft plastics and foil to drop-off schemes and does not name the rubbish bin. The app's Guide says rubbish. So the bin is rubbish and the sentence also offers the drop-off (30 things, marked `guide-aligned`).
  2. **Six things go to rubbish by elimination**, because the standard bars them from recycling and names no other bin: a mug, a plate or bowl and a drinking glass when they cannot be donated, a receipt, shredded paper, and a container under 50 mm. They are marked `elimination` and a test stops the list growing.
  3. **Things with no official destination were left out or moved to the no-rule group.** Nothing was invented.

## Recognition
- **Model:** TinyCLIP ViT-40M/32 image encoder (Microsoft, MIT licence), converted to Core ML and compressed to 8 bits: 38 MB. Each thing's English description was turned into a label on the Mac, so only the image half ships. Both licence texts ship and show under Settings, Acknowledgements.
- **Why not Apple's:** Apple's stock classifier has no label for batteries and could not name a takeaway cup. Apple's MobileCLIP is licensed for research only. Image input for Apple's on-device language model needs iOS 27.
- **Measured** on 228 real photographs of 59 kinds of thing from Wikimedia Commons, through the same code the app ships (`lens-eval score`):

| Measure | Result |
|---|---|
| Right thing named first | 74% |
| Right thing in the top three | 87% |
| Photographs given a confident answer | 39% |
| Confident answers with the right bin | 95.5% (97.7% once two mislabelled test photographs are corrected) |

- The app answers confidently only at a running probability of 0.75 or more over three steady readings. Otherwise, after about two seconds, it shows "Not sure about this one." with up to three candidates.
- **Limits of that measurement:** the photographs are cleaner than a dim kitchen; several things have only one or two photographs; the descriptions and the threshold were adjusted after seeing these same photographs, so this is not an independent test. Empty scenes and most everyday objects outside the catalogue were not measured.
- **Known weak spots:** glass bottles are often named as plastic drink bottles (the app holds back when the bins would differ); the plain underside of a plate reads as a disposable plate; a crushed aerosol reads as a drink can.

## What was checked on 15 November (run from this tree)
- Engine: 69 tests pass on the Mac, including every string in all five languages.
- App: the project regenerates unchanged; 84 unit tests pass (2 skipped, as before this work); 14 Sort interface tests pass; `scripts/check-localizations.py` prints PASS.
- A release build succeeds: 62 MB, with the model and without the debug sample pictures.
- In the Simulator the real recogniser runs (processor only, checked against a known answer at start-up). On the five generated sample photographs, unsteered: jar, phone and banana skin right; mug and bag "not sure"; none confidently wrong. Sorting writes the log and shows under "Last sorted".
- Screens were looked at in English, Chinese and te reo Māori.
- Later the same day a debug-only device check was added (two files: `LensDebug.swift` and `BinDayNZApp.swift`). After it, the project regeneration, the 84 unit tests, the 14 Sort interface tests and the localisation check were run again and pass.
- The release configuration was then run in the Simulator for the first time: Today, the Sort tab (no camera there, so it offers the list), the list with "Last sorted" and a thing's page all work.

## On the iPhone (15 November)
- **What is on the phone:** Bin Day NZ 2.0 (7), the release configuration, 52 MB, signed for development with the profiles already on this Mac (nothing was created or changed in the developer account). The app was not on the phone before, so nothing was replaced and it starts at set-up. Its binary was searched for the debug launch flags and has none.
- **The phone runs iOS 27.0.1.** The build uses the iOS 26 SDK from Xcode 26.3.
- **The device check ran on the phone once, with your go-ahead.** In a debug build, `-LensSelfTest` prints, as the app starts: how long the recogniser took to load, what it makes of each of the five sample pictures and how long each reading takes, whether the real cut-out code returns an outline, and the app's memory. It reads and writes none of the app's saved data; it leaves one small text file in the app's temporary folder. A debug build was swapped in, launched from the Mac with that flag, stopped after 14 seconds, and the release build was put back.

| | iPhone 12 (processor and Neural Engine) | Simulator on the Mac (processor only) |
|---|---|---|
| The model's start-up check | passed | passed |
| Recogniser ready after | 6.2 s (first load after an install) | 0.7 s |
| One reading | 16 ms (the first 17 to 23 ms) | about 50 to 60 ms |
| jar | glass-jar 0.86 | glass-jar 0.85 |
| mug | ceramic-mug 0.79 | ceramic-mug 0.81 |
| phone | mobile-phone 0.92 | mobile-phone 0.92 |
| scraps | eggshells 0.40, vegetable-scraps 0.16, citrus-peel 0.09 | eggshells 0.34, vegetable-scraps 0.18, citrus-peel 0.10 |
| bag | cling-film 0.44, clear-plastic 0.15, bubble-wrap 0.09 | cling-film 0.47, clear-plastic 0.13, bubble-wrap 0.08 |
| Cut-out of each picture | one outline each, 62 to 100 points, about 0.3 s (0.65 s for the first) | not available |
| App memory with the model loaded | 79 MB | 48 MB |

- **What this settles:** the phone uses the real model and gives the same answers as the Simulator, within 0.06. A reading takes 16 ms on the phone and about 50 ms in the Simulator, which uses only the Mac's CPU. The native Mac evaluator measured a median of 8 ms. The cut-out code works on a device.
- **What it does not settle:** the pictures were stills, so the live camera is still unchecked. The check reads the whole sample picture; the tab reads only the square the ring covers, so the tab's own answers differ (it says "not sure" for the mug). The full output is in `device-check-iphone12.txt`.
- **How it got there:** a first attempt launched the app on the phone with sample data and other test flags; the permission check in Claude Code blocked it. The check was then changed to run as the app starts with no sample data, and you approved running it.
- **The release build has not been opened from the Mac.** The app ran on the phone only for the 14 seconds of the check, in the debug build.
- **Things to look at when trying it:** the first opening of Sort shows "Getting ready…" for about six seconds (later openings should be quicker; that was not measured); the picture stays upright when the phone is tipped over a bench; the ring, then an outline, then the bin; "Not this?"; the torch; leaving the app and coming back; the green camera dot going out when you leave the tab; "Last sorted" in the list.

## Not verified
- **The camera on a device**: the session, frame orientation, torch, interruptions, the held frame lining up with the live picture, the camera indicator going out.
- **Cut-outs from camera frames**: the cut-out code works on the phone with still pictures (see above), but the outline has not been seen over a live picture. Without a cut-out the ring takes the bin's colour.
- Heat and battery on an iPhone, and how long later model loads take. The first load took 6.2 s on the iPhone 12, behind "Getting ready…", and a reading takes 16 ms.
- VoiceOver and the largest text sizes were wired but not walked through. Haptics cannot be felt in the Simulator.
- **The translations.** They were made by a model. A clean-up pass removed invented and wrong te reo Māori words, including one that was badly wrong. `translations/REVIEW.md` lists what a fluent speaker should check in each language.
- Five older accessibility tests for Today and Schedule fail. They fail the same way on the last commit, so they are not from this work.

## To run it
```
xcodegen generate &&
xcodebuild -project BinDayNZ.xcodeproj -scheme BinDayNZ -configuration Debug -destination 'platform=iOS Simulator,id=26D3BA53-8BCD-46CD-B90A-575E82DCA61A' -derivedDataPath /tmp/bindaynz-sim build &&
xcrun simctl bootstatus 26D3BA53-8BCD-46CD-B90A-575E82DCA61A -b &&
xcrun simctl install 26D3BA53-8BCD-46CD-B90A-575E82DCA61A /tmp/bindaynz-sim/Build/Products/Debug-iphonesimulator/BinDayNZ.app &&
xcrun simctl launch 26D3BA53-8BCD-46CD-B90A-575E82DCA61A com.bindaynz.app -BinDaySeedSample -LensSample jar
```
You can use your own simulator instead by replacing the simulator ID throughout.

Debug launch flags: `-LensSample jar|mug|phone|scraps|bag` (the real pipeline on a sample picture), `-LensFixture <thing id>` (skip recognition), `-LensState intro|denied|unavailable|unsure|looking`, `-LensOpenList`, `-LensOpenItem <thing id>`, `-LensNoCutout`, `-LensSelfTest` (the device check, then the catalogue report once Sort is open). Run `SortUITests` on its own after uninstalling the app.

To put a build on the iPhone (the phone paired with this Mac; the build folder must be outside Google Drive):
```
xcodebuild -project BinDayNZ.xcodeproj -scheme BinDayNZ -configuration Release -destination 'generic/platform=iOS' -derivedDataPath /tmp/bindaynz-device DEVELOPMENT_TEAM=<team id> CODE_SIGN_STYLE=Automatic build
xcrun devicectl list devices
xcrun devicectl device install app --device <identifier> /tmp/bindaynz-device/Build/Products/Release-iphoneos/BinDayNZ.app
```
This needs no `-allowProvisioningUpdates`: the two "iOS Team Provisioning Profile" files already on this Mac cover the phone until November 2027. For the device check, build `-configuration Debug` instead and launch with `xcrun devicectl device process launch --device <identifier> --console -- com.bindaynz.app -LensSelfTest`. The `--` matters: without it devicectl reads `-LensSelfTest` as its own `-l` option. Stop it with Control-C once it prints `LENS DEVICE CHECK END`, then install the release build again.

Engine tests and the accuracy tool need a build folder outside Google Drive:
```
cd Packages/LensCore
swift test --scratch-path /tmp/lens-spm
swift run --scratch-path /tmp/lens-spm -c release lens-eval score <photos folder> --map <map.json>
```

## If the catalogue changes
The label table must be rebuilt whenever a thing or its description changes; a test fails until it is. `Packages/LensCore/Tools/model/README.md` has the steps. The Python environment and the downloaded weights were in a scratch folder that does not survive a reboot; `build_all.sh` rebuilds them (about 2.5 GB of downloads).

## The test photographs
`testset/` holds the manifest (file, label, source page, author, licence), the label map and the scripts that fetched them. The photographs themselves are not in the repository: 228 files from Wikimedia Commons under public domain, CC0, CC BY or CC BY-SA licences, each looked at before it was kept.

## Open decisions
1. Try the camera on the iPhone, where the release build is installed. This is the step that matters most.
2. Whether to gather more test photographs (empty scenes, everyday objects outside the catalogue, the thin labels).
3. A fluent speaker for the translations, te reo Māori first.
4. Which version this ships in. Version 2.0 (7) is in App Review without it. The app's download grows by about 38 MB.
5. The model's licence is MIT. OpenAI's own description of the original CLIP model called deployed use "out of scope" when it was published. That is a statement of intended use, not a licence term, and it is your call.
6. The tab reads about three frames a second. A reading takes 16 ms on the iPhone 12, so it could read faster and settle sooner; whether to is a judgement about battery and heat, best made after trying the camera.
