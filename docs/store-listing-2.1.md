# Bin Day NZ: App Store listing, version 2.1 (draft)

Drafted 29 November 2026. English (en-AU) only. The canonical text is `metadata/version/2.1/en-AU.json` (same keys as 2.0.1). Nothing has been pushed to App Store Connect. App name and subtitle ("Bin Day NZ", "Never miss recycling week") and the support URL are unchanged.

## What changed from the 2.0 listing, and why

| Field | Change | Why |
| --- | --- | --- |
| Promotional text | Now leads with Sort and the Auckland council page. | The 2.0 line is still true but says nothing about what 2.1 adds. 166 of 170 characters. |
| Description | New Sort bullet. The "Good to know" paragraph is split in two: a new "Collection dates" paragraph, then the caveats. Privacy sentence now covers camera pictures. | See below. Everything else is the 2.0 text. |
| Keywords | Added `camera`, `sort`, `Auckland`; dropped `waste`, `schedule`, `garden` to stay within 100 characters (it is 99). | None repeats a word in the name or subtitle. |
| What's New | Rewritten for 2.1. | 2.0.1's text was only about the setup fix. |

Claims in 2.0 that 2.1 made untrue or incomplete:

- "Bin Day NZ doesn't fetch them for you" is no longer true. Auckland's dates are read from the council's own page inside the app (`docs/privacy-policy.md`), and 13 other councils publish open data the app uses to suggest dates from the address (`docs/collection-area-data.md`: Christchurch, Invercargill, Palmerston North, Carterton, Gisborne, Gore, Marlborough, Masterton, New Plymouth, South Wairarapa, Southland District, Taupō, Waimakariri). The text says that, and that people still check and confirm the dates.
- "Everything stays on your device" needed a camera clause. The privacy policy says camera frames are read on the device and never sent to the developer or anyone else. The Auckland page is the exception to "nothing leaves", and the text names it as the council's page.
- Sort is described as unsure at times. The README for the build (`docs/design/lens-build-2026-11-15/README.md`) shows it answers confidently on only some pictures, and says "Not sure about this one." otherwise. No accuracy numbers are used in the listing: they come from clean test photographs, were tuned on the same set, and the live camera has not yet been checked on a device.

Left out on purpose: the 2.0.1 setup fix gets one short line in What's New only. "AI", "smart" and similar words are not used. Sort needs iOS 26, as the rest of the app does, so no new requirement line.

Before submitting, check: the live camera on a real iPhone (README "Not verified"); that the Auckland council page still loads; and that the council open data is within 400 days (`AddressScheduleService.maximumDataAgeInDays`), refreshing it before release if not.

## Screenshot plan

Existing 2.0 files are in `docs/store-assets/2.0/`. The 2.0 sample schedule is Auckland, rubbish weekly on Tuesday. The Simulator has no camera, so Sort shots use the debug flags (`-LensFixture <thing id>`, `-LensState unsure`, `-LensOpenList`, `-LensOpenItem`). A fixture picture is not a live camera, so no shot should imply one: use the result screens, not a viewfinder full of a fake scene. Council shots need the Auckland page loaded, which needs a network, so capture them on a day the page is up.

New shots needed (same 9:41 status bar, RGB output, per `docs/store-listing-2.0.md`):

- N1 Sort result: a thing named with its bin, the one thing to do first, and the source link.
- N2 Sort, "Not sure about this one.", with candidates and the list option.
- N3 Council dates: the schedule editor showing dates drafted from an address, with the "check with your council" note (use a council from the open data table, for example Christchurch).
- N4 Auckland Council's page inside the app (Get dates from Auckland Council).

### iPhone 6.9" (`IPHONE_67`) and 6.5" (`IPHONE_65`): 10 each

| Order | Source | Screen |
| --- | --- | --- |
| 1 | `01-today.png` keep | Today, "Out tonight" |
| 2 | N1 new | Sort result |
| 3 | N2 new | Sort, not sure |
| 4 | N4 new | Auckland Council's page in the app |
| 5 | N3 new | Dates drafted from an address |
| 6 | `03-schedule.png` keep | Schedule |
| 7 | `04-guide.png` keep | Guide |
| 8 | `06-setup-complete.png` keep | You're set |
| 9 | `09-home-widget.png` keep | Home Screen widget |
| 10 | `08-today-dark.png` keep | Today, dark |

Dropped from 2.0 to stay at 10: `02-today-at-kerb.png`, `05-schedule-editor.png` (N3 replaces it), `07-settings.png`. Make the 6.5" set by resizing the 6.9" images as in 2.0.

### iPad 13" (`IPAD_PRO_3GEN_129`): 8

| Order | Source | Screen |
| --- | --- | --- |
| 1 | `01-today.png` keep | Today |
| 2 | N1 new | Sort result |
| 3 | N2 new | Sort, not sure |
| 4 | N4 new | Auckland Council's page |
| 5 | `03-schedule.png` keep | Schedule |
| 6 | `04-guide.png` keep | Guide |
| 7 | `06-setup-complete.png` keep | You're set |
| 8 | N3 new | Dates drafted from an address |

Dropped: `02-today-at-kerb.png`, `05-schedule-editor.png`, `07-settings.png`. No dark or widget shot on iPad, as in 2.0.

Total new captures: 4 per device set (12 images), plus re-using 6 (iPhone) or 4 (iPad) existing ones unchanged.
