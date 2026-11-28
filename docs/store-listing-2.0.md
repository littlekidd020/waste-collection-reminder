# Bin Day NZ: App Store listing, version 2.0

Prepared 9 November 2026 for the Kerb redesign (commit `06cc89b` plus the 2.0 (7) release changes). English (en-AU) only; the canonical text lives in `metadata/version/2.0/en-AU.json` and was pushed with `asc metadata push`.

## App name and subtitle

Bin Day NZ — Never miss recycling week (unchanged).

## Promotional text

Rubbish, recycling, glass, garden and food scraps, sorted for any New Zealand household. Choose your council, set each bin once, and see what goes out tonight.

## Description

Never wonder whether it's recycling week again. Bin Day NZ stands your household's bins on the screen, tells you in one line whether they go out tonight, and reminds you the evening before and the morning of. It works for every New Zealand council, with rubbish, recycling, glass, garden and food scraps each on their own weekly or fortnightly schedule.

- Today: one glance tells you whether bins go out tonight, and which ones. Swipe them to the kerb once they're out and that collection's reminders go quiet.
- Schedule: the next fortnight, the month, and your next six collections.
- Guide: what goes in each of your council's bins, with links to the official sources.
- Notifications: an evening-before and a morning-of reminder for each collection, plus an optional reminder to bring the bins in.
- Widgets: the next collection on your Home Screen or Lock Screen.
- Calendar: optional recurring events in Apple Calendar, or a 90-day .ics export.
- Holidays: move or skip a single collection without changing the regular schedule.
- Five languages: English, te reo Māori, Simplified Chinese, Hindi and Korean.

Good to know: you choose your council from all 67 and set each bin's schedule yourself after checking the council's website, which remains the source for your dates; Bin Day NZ doesn't fetch them for you. Shared bins, private services and island collections may differ. Reminders are scheduled in batches and renew whenever you open the app, so open it now and then. Adding your address is optional and only labels your schedule. There's no account, no ads and no tracking, and everything stays on your device.

## Keywords

rubbish,food scraps,collection,reminder,widget,council,kerbside,calendar,waste,schedule,glass,garden

## What's New in 2.0

Bin Day NZ 2.0 is a new app from the ground up.

- A new look. Your household's bins stand on the screen, and Today tells you in one line whether they go out tonight. Swipe them to the kerb once they're out and that collection's reminders go quiet.
- Every New Zealand council. Choose yours from all 67, with glass, garden and food-and-garden bins where your council offers them, holiday notices for your region, and address search across the country.
- Schedule shows the next fortnight, the month and your next six collections. The Guide gives each of your bins its own page.
- The app starts in your device's language when it is one of the five it ships in.

Bin Day NZ 2.0 requires iOS 26. Your saved schedule and reminders carry over; please check your council and dates once after updating.

## Screenshots (captured 9 November 2026)

Final PNGs live in `docs/store-assets/2.0/`, captured on Xcode 26.3 simulators (iOS 26.2) with the status bar overridden to 9:41 and full battery. The sample schedule is Auckland Council, rubbish weekly on Tuesday, recycling fortnightly from 10 November and food scraps fortnightly from 17 November, with reminders allowed, so Today shows "Out tonight" for the Tuesday collection and "Reminders on".

| Order | File | Screen |
| --- | --- | --- |
| 1 | `01-today.png` | Today: "Out tonight", rubbish and recycling standing on the linen, the following collection, reminder status |
| 2 | `02-today-at-kerb.png` | Today after the swipe: "Done for tonight", reminders for this collection off, Undo |
| 3 | `03-schedule.png` | Schedule: the next fortnight, the month grid, the first of the next collections |
| 4 | `04-guide.png` | Guide: the rubbish bin's page with yes and no columns |
| 5 | `05-schedule-editor.png` | Your bin schedule: recycling and food scraps on alternate fortnights |
| 6 | `06-setup-complete.png` | You're set: next collection, widget and share cards |
| 7 | `07-settings.png` | Settings sheet: schedule, notifications, reminder times |
| 8 | `08-today-dark.png` | Today in the dark appearance |
| 9 | `09-home-widget.png` | Home Screen with the medium widget: tomorrow's bins and the following collection |

Sets:

- `iphone-6.9/` 1320×2868 from iPhone 17 Pro Max, display type `IPHONE_67` (Apple's 6.9-inch slot).
- `iphone-6.5/` 1284×2778, the same images resized with Pillow, replacing the legacy `IPHONE_65` set.
- `ipad-13/` 2064×2752 from iPad Pro 13-inch (M5), display type `IPAD_PRO_3GEN_129`: screens 1 to 7 only. The iPad editor keeps the default schedule (food scraps weekly), and the dark capture is left out because `XCUIDevice.shared.appearance` did not switch the iPad simulator within the test.

Capture is reproducible with two UI tests in `BinDayNZUITests/StoreScreenshotUITests.swift`:

1. Uninstall the app from the simulator, set light mode, run `xcrun simctl status_bar <udid> override --time 9:41 --batteryState discharging --batteryLevel 100 --wifiBars 3 --cellularBars 4`, then run `testCaptureStoreScreenshots` (onboarding, editor, Today, Schedule, Guide, Settings).
2. Without uninstalling, run `testCaptureExtraScreenshots` on the same simulator: it rolls the bins to the kerb, undoes, switches the device to the dark appearance for Today and the Guide, and restores light.
3. The widget frame is a Home Screen capture after adding the medium widget by hand on a simulator build that carries the App Group entitlement: a `CODE_SIGNING_ALLOWED=NO` build has no simulated entitlements, so its widget cannot read the shared schedule and shows "Confirm your schedule"; build with `DEVELOPMENT_TEAM=<your team id>` instead and seed with `-BinDaySeedSample`.
4. Export with `xcrun xcresulttool export attachments --path <bundle>.xcresult --output-path <dir>`; the attachments are already RGB. `simctl io screenshot` writes RGBA, which App Store Connect rejects, so flatten anything captured that way.

Traps met this time: xcodebuild shuts a simulator it booted headlessly when the run ends, which drops the status-bar override, so reapply it before each run; the bin toggles must be found by their exact name (the shared bin row no longer adds a second accessibility label); on iPad the frequency popover is still animating when its items first exist, so the test waits a second and verifies the choice.

Upload (version 2.0 is in PREPARE_FOR_SUBMISSION, so the sets can be replaced directly):

```
asc screenshots upload --app 6761326182 --version 2.0 --locale en-AU --path docs/store-assets/2.0/iphone-6.9 --device-type IPHONE_67 --replace --confirm
asc screenshots upload --app 6761326182 --version 2.0 --locale en-AU --path docs/store-assets/2.0/iphone-6.5 --device-type IPHONE_65 --replace --confirm
asc screenshots upload --app 6761326182 --version 2.0 --locale en-AU --path docs/store-assets/2.0/ipad-13 --device-type IPAD_PRO_3GEN_129 --replace --confirm
asc screenshots list --app 6761326182 --version 2.0 --locale en-AU
```

## Builds

- Build 6 (2.0) was uploaded first and is unused: the shared bin row gave every bin toggle a doubled VoiceOver label ("Food Scraps, Food Scraps"), found while re-running the screenshot test. The fix is in build 7, which is the submitted build.
