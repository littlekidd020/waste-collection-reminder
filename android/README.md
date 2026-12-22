# Bin Day NZ for Android

A single native Jetpack Compose app, package `nz.bindaynz.app`. Use JDK 21, Android SDK platform 37.1, Build Tools 37.0.0 and platform-tools. Compose 1.13.1 requires compile SDK 37.1. The target SDK is 37. Minimum Android 9 (API 28). Open this directory in Android Studio or run the following commands from `android/` on the Mac.

```sh
export JAVA_HOME=/opt/homebrew/opt/openjdk@21/libexec/openjdk.jdk/Contents/Home
export ANDROID_HOME=/opt/homebrew/share/android-commandlinetools
export PATH="$JAVA_HOME/bin:$ANDROID_HOME/platform-tools:$ANDROID_HOME/cmdline-tools/latest/bin:$PATH"
sdkmanager "platforms;android-37.1" "build-tools;37.0.0" "platform-tools"
# Optional for emulator testing on Apple silicon
sdkmanager "emulator" "system-images;android-36.1;google_apis;arm64-v8a"
./gradlew :app:testDebugUnitTest :app:assembleDebug
./gradlew :app:installDebug
adb shell am start -n nz.bindaynz.app/.MainActivity
```

The debug APK is at `app/build/outputs/apk/debug/app-debug.apk`. Test reports are under `app/build/reports/tests/testDebugUnitTest/`. The first build needs internet for build tooling and dependencies. The app has no internet permission, analytics or accounts. User-selected council and guide links open externally.

The wrapper pins Gradle 9.6.0 and verifies the distribution SHA-256. The version catalogue pins AGP 9.5.3, Kotlin 2.3.10 using AGP built-in Kotlin, and the December 2026 Compose BOM. JVM bytecode targets 17.

## Capture the board

With the debug build installed, allow notifications if you want the enabled reminder label on Android 13 or later. Use a dedicated test device for captures.

```sh
adb shell pm grant nz.bindaynz.app android.permission.POST_NOTIFICATIONS
adb shell am start -S -n nz.bindaynz.app/.MainActivity --ez seedSample true --es now 2026-12-14T18:00
```

The separate sample profile starts in Auckland in December 2026. Rubbish is weekly. Recycling joins it on Tuesday 15 December and food scraps on Tuesday 22 December. Switch the device between light and dark appearance. Add **Tonight** and **Tonight + next** through the launcher’s widget picker. The frozen clock persists through process restarts and widget refreshes. It suppresses real alarms. Re-seeding replaces only the sample. Return to the regular profile and live Auckland time before testing alarms.

```sh
adb shell am start -S -n nz.bindaynz.app/.MainActivity --ez seedSample false
```

Both extras are debug-only. Pass `--es now live` without a seed to resume real time while keeping the active profile.

## Implementation

All Kotlin sources are under `app/src/main/java/nz/bindaynz/app/`.

- `core/` contains Android-free recurrence, exceptions, Monday-first month calculations, English Today copy, reminder plans, holiday suggestions, council data, bin guidance and catalogue rules. Collections use Pacific/Auckland wall time even when the device travels. The ported holiday table covers December 2026 through November 2027. The schedule sheet offers one-day changes for supported policies after confirmation. Other councils link to their guidance. The engine supports moved and cancelled occurrences. There is no general exception editor.
- `ProfileStore.kt` stores a JSON profile in Preferences DataStore. Onboarding uses council or locality search and manual dates. Enable each service you use, choose a date and set its frequency. Auckland inorganic collections require a booking and stay in Guide only. No address lookup, property verification or automatic council feed is included.
- `MainActivity.kt` and `ui/` implement onboarding, Today, Schedule, Sort, Guide and Settings. The fixed light and dark themes use system typography. Eight PNGs in `drawable-nodpi` were resized with `sips -Z 600`.
- `ui/Sort.kt` binds CameraX preview and analysis on permission. It reads the square inside the drawn frame up to three times a second. `lens/LensTracker.kt` waits for a steady answer, then the panel shows the bins, or up to three candidates. Manual lookup works without a camera and can ask follow-up questions. Search for **glass jar** in Auckland and Hamilton to compare recycling with separate glass. Both send the lid to rubbish with an alternative drop-off.
- `lens/` recognises things on the phone with the same TinyCLIP weights and label table as iOS. `LensEncoder.kt` runs the image encoder in plain Kotlin with int8 arithmetic, so there is no native library or extra dependency. `python3 tools/convert_model.py` rebuilds `assets/lens/` (40 MB) from LensCore’s Core ML files. Run it whenever the iOS model, label table or catalogue prompts change. `LensEncoderTest` compares the result with Core ML’s known answer. To see each reading in logcat, run `adb shell setprop log.tag.Sort DEBUG`.
- `reminders/Reminders.kt` rolls forward the next alarm and a separate Auckland midnight refresh after edits, wakes, reboot, package replacement and clock or timezone changes. Private preferences cache pending IDs and fire times. On Android 12 and later, onboarding and Settings offer **On-time reminders** if exact alarms are unavailable. The button opens Android’s Alarms & reminders page for Bin Day NZ. Returning to the app or receiving the permission grant broadcast refreshes the schedule. Without access, alerts use inexact alarms and may arrive late. The midnight refresh stays inexact. **They're out** suppresses put-out reminders for that collection and retains bring-in. **Snooze** adds one hour.
- `Widgets.kt` implements two Glance providers. Launcher dimensions vary. Tap either widget to open the app.
- Run `python3 tools/generate_data.py` from this directory to regenerate council and guide data and recopy the 147-item LensCore catalogue. Swift files and Packages are inputs only.

## Verification

On 12 December 2026, the app was built and run on an Android 16 emulator. All 12 JVM tests in that build passed. Emulator checks covered Today, dark mode, Schedule, Sort search and the glass jar verdict, Guide, onboarding, Settings, the 7:00 pm reminder with **They're out** and **Snooze**, and the 2×2 Tonight widget.

After the reminder and widget fixes, the Kotlin app sources compiled directly against cached dependencies and all 13 JVM tests passed under JUnit, including the new widget label test. The sandbox blocked Gradle’s file-lock socket, so the revised APK has not been rebuilt or run here.

Pending checks include the new permission flow and widget wording on the emulator, a real device, camera preview on hardware, reboot rescheduling, Doze delivery, visual inspection of the 4×2 widget, TalkBack and large fonts.
