# Brief: LensCore (catalogue, rules, recognition, cut-outs)

You are building the engine behind the Sort tab of Bin Day NZ. First read, in this order:
1. `<scratch>/lens/SPEC.md` (shared spec and rules for everyone; `<scratch>` is defined there).
2. `Packages/LensCore/Sources/LensCore/LensAPI.swift`, `LensEngine.swift`, `LensLog.swift`, `Fixture.swift` in the repo (`/Users/kexinli/My Drive/AI Projects/waste collection reminder`).
3. `<scratch>/lens/research/nz-rules.md`: the sourced New Zealand rules. This is your only source of rules, together with the app's own reviewed guide lists in `BinDayNZ/Models/BinType.swift` and `BinDayNZ/Models/BinGuide.swift`.
4. `docs/design/round-seven-2026-11-14/prototypes/lens/NOTES.md` and its `Sources/Direction/Model/Sorter.swift` and `tools/bake.swift` (the prototype's sorter, Vision calls, mask-to-outline tracing). Reuse what is sound.
5. `<scratch>/lens/research/models.md` (background on recognition models; Phase 2 depends on it).

Another engineer is building the interface in the app target **at the same time**, compiling against the package in the repo. That shapes how you work.

## How to work
- **Work in a private copy.** Copy `Packages/LensCore` to `<scratch>/lens/core-work/LensCore` and do all editing, building and testing there:
  `swift build --scratch-path <scratch>/lens/spm` and `swift test --scratch-path <scratch>/lens/spm`.
- **Publish only when green.** When the copy builds and its tests pass, copy it back over `Packages/LensCore` in the repo with `rsync -a --delete --exclude .build --exclude .swiftpm`. Never leave the repo copy in a state that does not compile. Publish at each milestone below, not only at the end.
- **The API is frozen.** Do not rename, remove or change the signature of anything public in `LensAPI.swift`, `LensEngine` or `LensLog`. You may add. If the contract is wrong, say so in your report; do not change it.
- You own `Packages/LensCore/**` only. Do not edit anything else in the repo.
- Phase 1 needs no downloads. Do not download anything.

## Phase 1

### 1. The catalogue
Replace `Fixture.swift` with a real catalogue in `Sources/LensCore/Resources/catalog.json`, loaded through `Bundle.module`, and delete the fixture.

- **Scope:** the things a household actually holds over a bin. Aim for 90 to 130. Cover every row of the item table in `nz-rules.md` that has an outcome, and split broad rows into the things people would look for (for example "glass bottle", "glass jar", "wine bottle"; "aluminium drink can", "steel food tin"; "milk bottle", "soft-drink bottle", "shampoo bottle", "yoghurt pot", "ice cream tub", "meat tray").
- **Sourcing tiers.** Each rule row in `nz-rules.md` is marked stated directly, follows from a stated rule, or no official source found.
  - Stated directly, or follows from a stated rule: the thing gets a verdict, and the catalogue records the source numbers.
  - No official source for where it goes: include the thing only if one of the app's existing guide lists states it (for example rubbish accepts "Broken glass, securely wrapped" and "Nappies and sanitary products"); cite that as source `app-guide`. Otherwise leave the thing out and list it in `NOTES.md` under "Left out".
  - Where the national rule says "not in recycling" but names no bin, do not invent one. If the app's guide lists do not settle it either, leave it out.
  - Never soften or extend a rule. If the source says lids are excluded unless tethered, say that.
- **Data model.** Design it so that one translator can fill in four more languages without touching rules. Suggested shape: a `text` table (`key` to `{ "en": … }`) that holds every name, sentence, rule line, question and source title; `sources`; `dropOffs`; `groups`; `questions`; and `items`, where an item has an id, a group, a name key, English search words, English recognition prompts (two to four short phrases describing how it looks, for example "a glass jam jar with a metal lid"), the stock Vision labels that mean it, and its outcome: one or two parts, each with a stream class, an instruction key, a rule-line key and source ids, optionally behind one yes-or-no question.
- **Stream classes resolve per household** (`LensHousehold.streams`):
  - glass: the glass stream if the household has one, otherwise recycling.
  - recycling: recycling.
  - food: food scraps if present, otherwise organics, otherwise rubbish with a sentence that says the household has no food scraps collection.
  - garden: garden waste if present, otherwise organics, otherwise no kerbside bin.
  - rubbish: rubbish.
  - no bin: a `LensDropOff` (batteries, electronics, soft plastics, cartons, hazardous, medicines and so on, as the sources support) with its official link where `nz-rules.md` gives one.
  Write the fallback sentences from the sources. Where no source says what to do, say only that the household's kerbside bins do not take it and to check with the council.
- **Sentences.** One short sentence per part: the one thing to do first, or the reason. Plain words, New Zealand spelling, no exclamation marks, at most about 70 characters. Examples of the register: "Rinse it." "Lids stay out of recycling." "Batteries start fires in rubbish trucks. Tape the ends and drop them off." Every sentence must be supported by the cited source.
- **Questions.** Keep them to a handful, each yes-or-no and each backed by a source: for example whether a plastic scrunches into a ball (soft plastic), and whether a container is marked 1, 2 or 5.
- **English only for now.** A translator fills in zh-Hans, mi, ko and hi later. Write a test `LocalizationCompletenessTests` that fails while any text lacks any of the five languages, and exclude it from your own green runs with `--skip LocalizationCompletenessTests`.

### 2. The engine
Make `LensEngine` real behind its existing public methods: load and validate the catalogue once, `outcome(for:household:answers:)` from the rules, and `search(_:language:)` over names and search words in the given language and in English, insensitive to case and diacritics, prefix matches first.

### 3. Recognition, first tier
A recogniser built on Apple's stock classifier (`VNClassifyImageRequest`), mapping its labels to catalogue things through the catalogue's label lists. Follow the prototype's finding: a label counts only at Vision's own precision points. It is the fallback when no better model is bundled, and it is expected to be weak (it has no battery label). It does not work in the iOS Simulator; there `isUsable` must be false. Design the recogniser code so that a second, embedding-based recogniser can be added in Phase 2 and preferred by `makeRecognizer()` when its model file is present.

### 4. Cut-outs
A segmenter on `VNGenerateForegroundInstanceMaskRequest`: lift the instance nearest the point, return the cut-out, its box and its outline in unit space (origin top left). Port the outline tracing and tidying from the prototype's `tools/bake.swift`. It must return nil in the Simulator rather than fail.

### 5. The tracker
Replace the skeleton `LensTracker` with real voting over frames. It answers `.sure` only when the view is steady and the leading candidates would all get the same verdict for this household, or one candidate clearly leads. It answers `.unsure` with up to three things when the view is steady but the candidates disagree on the verdict, and `.searching` otherwise. Put the thresholds in one place with a comment on how each was chosen.

### 6. A Mac command-line tool
Add an executable target `lens-eval` (macOS only) to the package:
- `lens-eval selftest`: catalogue statistics, the recogniser in use, and for each image in a folder the top three guesses with confidences, the reading, the verdict and timings.
- `lens-eval score <folder> [--map file.json]`: for a folder of images in sub-folders named by label, top-1 and top-3 accuracy, whether the final bin was right, how often it abstained, the worst confusions and timings. This is how accuracy will be measured honestly later; make its output a plain table that can be pasted into a report.
The prototype's five generated bench photographs are at `<scratch>/r7/lens/` (look for the photo files the bake tool read). They are generated pictures, not evidence of accuracy; use them only as smoke tests.

### 7. Tests (all run on the Mac with `swift test`)
Catalogue integrity (unique ids; every text key resolves; every part has a rule line and at least one source; no placeholder text; sentences within length); every thing reaches a verdict for every sensible household (with and without glass, food scraps, organics, garden waste); every question answers both ways; search; tracker sequences; the log; the segmenter on a bench photo when the file exists.

### 8. Notes
`Packages/LensCore/NOTES.md`: the data model, how to add a thing, the sourcing tiers, what was left out and why, the thresholds, what is untested.

## Phase 2: do not start it
A better recogniser (an image-text embedding model with precomputed label embeddings) needs downloads the owner has not agreed to yet. When Phase 1 is published and green, stop and report. If the owner agrees, you will be asked to continue.

## Report back (under 400 words)
What is published and green, counts (things, groups, questions, drop-offs, sources), what you left out and why, what the stock recogniser made of the bench photos, anything in the contract or the rules research you think is wrong, and what is untested.
