# Build brief: Bin Day NZ for Android, phase 1 (Jetpack Compose)

You are building the native Android app in `android/` at the repo root. Write ONLY inside `android/`
(and you may read anything in the repo). Do not touch the iOS app, `project.yml`, or Packages.

## Design to implement
The approved design board is `docs/design/android-2026-12-12/canvas/index.html` with its notes
`docs/design/android-2026-12-12/NOTES.md` (you made both). Match it: Linen-and-clay colours (fixed light and dark
schemes, no dynamic wallpaper colour), Material 3 Expressive, edge-to-edge, the rendered bin props as hero objects.
The props: copy `BinDayNZ/Assets.xcassets/Props/*.imageset/*.png` into `res/drawable-nodpi/` (resize to <=600 px with
`sips -Z 600` to keep the APK small), names `prop_rubbish.png` etc. Fonts: use the system font (Roboto Flex if
available on device via default); no bundled font files.

## Project setup
- Gradle Kotlin DSL with a version catalog, a Gradle wrapper (gradle 9.x is installed at /opt/homebrew/bin/gradle; run
  `gradle wrapper` once inside android/ if you can, otherwise write the wrapper files by hand and say so).
- AGP 9.x / Kotlin 2.2+ / Compose BOM current stable as of late 2026; compileSdk/targetSdk 36, minSdk 28.
  If you are unsure of an exact latest version, pick a version you are confident exists rather than guessing high.
- applicationId `nz.bindaynz.app`, app name "Bin Day NZ". Single `:app` module is fine; put pure logic in a `core`
  package with no Android imports so it can be unit-tested on the JVM.
- JDK 21. ANDROID_HOME will be `/opt/homebrew/share/android-commandlinetools`. You probably cannot download
  dependencies or build inside your sandbox: write the code carefully; I will build and send you the compiler errors.

## Port the logic faithfully (read these Swift files first)
- `BinDayNZ/Models/BinType.swift` (bins, names, lid colours, tints, deep text colours)
- `BinDayNZ/Models/CollectionSchedule.swift`, `CollectionZone.swift`, `UpcomingCollection.swift`, `UserProfile.swift`
- `BinDayNZ/Services/ScheduleEngine.swift` (calendar fixed to Pacific/Auckland, weeks start Monday, anchor-based
  recurrence, changed/cancelled occurrences) -> Kotlin with java.time, ZoneId "Pacific/Auckland".
- `BinDayNZ/Services/NotificationService.swift` (`plan(...)`: evening/morning/bring-in reminders, identifiers,
  titles, snooze, "They're out" done action) -> AlarmManager (inexact `setWindow`/`setAndAllowWhileIdle`; exact only
  if `canScheduleExactAlarms()`), a BroadcastReceiver posting notifications with "They're out" and "Snooze" actions,
  rescheduling on BOOT_COMPLETED, TIMEZONE_CHANGED, TIME_SET and after schedule edits. Request POST_NOTIFICATIONS.
- `BinDayNZ/Views/Today/TodayCopy.swift` (the headline/instruction wording: "Out tonight", etc.) — reuse the exact
  English copy.
- `BinDayNZ/Models/Council.swift` (the 67-council directory: names, links, bins offered, holiday policy) and
  `BinDayNZ/Models/BinGuide.swift` (Guide content) -> Kotlin data (generate from the Swift source; keep every council).
- `BinDayNZ/Services/HolidayShiftService.swift`: port only if small; otherwise leave a TODO and say so.
- Sort: `Packages/LensCore/Sources/LensCore/Resources/catalog.json` (copy it into `assets/`), plus
  `Catalog.swift`, `Search.swift`, `LensAPI.swift` for how verdicts and parts (e.g. jar -> glass bin, lid -> rubbish with
  a drop-off alternative) are resolved per council. Port catalogue loading, text search and verdict resolution.
  The camera recognizer (TinyCLIP image encoder) exists only as a compiled Core ML model; there is NO Android model yet.
  Build Sort as: CameraX preview + a `Recognizer` interface with an implementation that reports "not available yet",
  so the screen honestly falls through to the "Not sure" state with Look again / "Find it in the guide" and a search
  field that uses the ported catalogue search. Do NOT fake recognition results.

## Screens (match the board)
1. Onboarding: welcome -> council picker (search the 67 councils) -> manual schedule entry (for each bin the council
   offers: weekly/fortnightly + the next collection date) -> notification permission -> set-up complete.
   Address search (board frame 7) may use android.location.Geocoder for suggestions but must say a map result is a
   suggestion, not confirmation; it is acceptable to ship the council picker + manual entry first and put the address
   search behind it.
2. Today (light/dark), 3. Schedule (month grid + day bottom sheet), 4/5. Sort, 6. Guide (HorizontalPager per bin),
   Settings (council, reminder times 7:00 pm / 7:00 am defaults, bring-in toggle, privacy note).
7. Glance widgets: 2x2 "tonight" and 4x2 "tonight + next", refreshed on day change and after edits.
Persist the profile with DataStore (JSON via kotlinx.serialization). No network, no analytics, no accounts.

## Debug sample
Support a debug intent extra / launch flag `seedSample=true` that seeds Auckland Council with rubbish weekly and
recycling/food scraps alternating fortnightly on Tuesdays (rubbish+recycling on Tue 15 Dec 2026), so screenshots match
the board. Also a debug-only override of "now" (e.g. extra `now=2026-12-14T18:00`) so I can capture Monday 14 Dec.

## Tests
JVM unit tests for the schedule engine (weekly, fortnightly, changes, month map, Auckland time zone across DST) and
reminder planning, and for catalogue search/verdict of "glass jar".

## Report
Finish with `android/README.md` (how to build/run/test, what is ported, what is stubbed and why) and a short reply
listing files, anything you were unsure of, and every place you left a TODO.
