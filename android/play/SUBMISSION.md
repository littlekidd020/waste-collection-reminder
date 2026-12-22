# Google Play submission: Bin Day NZ for Android 1.0 (1)

Everything Play Console asks for, prepared on 12 December 2026. Store text, graphics and release notes are in
`app/src/main/play/`, laid out for Gradle Play Publisher (see "Uploading from the command line"). The release bundle is `app/build/outputs/bundle/release/app-release.aab`, built with
`./gradlew :app:bundleRelease` once the upload key is set up (below).

## Owner-only steps (Play Console account)

1. **Developer account** at play.google.com/console: US$25 one-off fee and identity verification, which can
   take several days. A personal account created after 13 November 2023 must run a **closed test with at
   least 12 testers opted in for 14 days in a row** before it can apply for production access. An
   organisation account (needs a D-U-N-S number) skips that.
2. **Create the app**: name "Bin Day NZ", default language English (Australia) – en-AU, App (not game),
   Free. Accept the declarations.
3. **Upload key**: create it once and keep it backed up; Play App Signing holds the real signing key.

       keytool -genkeypair -v -keystore ~/.android/bindaynz-upload.jks -alias upload \
         -keyalg RSA -keysize 4096 -validity 10000 -dname "CN=Bin Day NZ"

   Then add to `~/.gradle/gradle.properties` (outside the repo, never committed):

       bindaynz.upload.storeFile=/Users/<you>/.android/bindaynz-upload.jks
       bindaynz.upload.storePassword=…
       bindaynz.upload.keyAlias=upload
       bindaynz.upload.keyPassword=…

## App content answers

| Section | Answer |
|---|---|
| Privacy policy | https://github.com/littlekidd020/waste-collection-reminder/blob/main/docs/privacy-policy.md (has an Android section; push main first) |
| App access | All functionality available without special access (no login) |
| Ads | No ads |
| Content rating (IARC) | Category: Utility, productivity, communication or other. Every content question: No. No user interaction or sharing, no location sharing, no purchases. Expected: Everyone / PEGI 3 |
| Target audience | 18 and over (also fine: 13+). Not designed for children, so the Families policy doesn't apply |
| News app | No |
| Government app | No (it links to council sites but is not made by a council) |
| Financial features | None |
| Health | None |
| Data safety | No data collected, no data shared. The app has no internet permission. Data is encrypted in transit: not applicable. Users can request deletion: not applicable (uninstall or clear storage) |
| Camera | Used on the device only, to recognise the item in view; frames are not saved, collected or shared |
| Exact alarms | `SCHEDULE_EXACT_ALARM` (user-granted, no declaration form needed). Not `USE_EXACT_ALARM` |
| Foreground service | None declared by the app (WorkManager's library permission only) |

## Store listing

All paths below are under `app/src/main/play/`.

- Title, short and full description: `listings/en-AU/*.txt`
- App icon 512×512: `listings/en-AU/graphics/icon/1.png`
- Feature graphic 1024×500: `listings/en-AU/graphics/feature-graphic/1.png`
- Phone screenshots 1080×2160: `listings/en-AU/graphics/phone-screenshots/` (sample week, Monday 14 December 2026, Auckland)
- Release notes: `release-notes/en-AU/default.txt`
- Category: House & home (alternative: Tools). Contact email: required by Play and shown publicly
- Countries: New Zealand only

## Release

1. Internal testing first: upload the AAB, add yourself as a tester, install from the Play link on a real phone.
2. Closed testing: 12+ testers for 14 days (personal accounts), then apply for production.
3. Production rollout, New Zealand.

## Uploading from the command line (Gradle Play Publisher)

The app module applies `com.github.triplet.play` 4.1.2. By default it uploads the app bundle to the
**internal** track as a **draft**, because Play rejects completed releases until the app has been published once.

One-off setup, owner only:

1. **First upload by hand.** Google's API can't register an app, so upload the first signed
   `app-release.aab` to Internal testing in Play Console.
2. **Service account.** In Google Cloud, pick or create a project and enable the *Google Play Android
   Developer API*. Create a service account, then add a JSON key under *Manage keys*.
3. **Play access.** In Play Console, open *Users and permissions*, invite the service account's email,
   and give it access to Bin Day NZ: releases to testing tracks and store listing edits. Leave production off
   until you want it.
4. **Point Gradle at the key.** Keep the key outside the repo, because the repo is public. Add this to
   `~/.gradle/gradle.properties`:

       bindaynz.play.credentials=/Users/<you>/.android/bindaynz-play-key.json

   Or put the key's JSON in the `ANDROID_PUBLISHER_CREDENTIALS` environment variable.
5. **Check it.** `./gradlew :app:bootstrapReleaseListing` downloads the live listing into `src/main/play`
   without changing Play. Review the diff with git before keeping it.

Everyday commands, run from `android/`:

    ./gradlew :app:publishReleaseListing      # text, icon, feature graphic, screenshots
    ./gradlew :app:publishReleaseBundle       # build, sign and upload to internal (draft)
    ./gradlew :app:publishReleaseBundle --track alpha --release-status completed   # closed test, live
    ./gradlew :app:promoteReleaseArtifact --from-track alpha --promote-track production

Bump `versionCode` in `app/build.gradle.kts` before each upload. The content rating, data safety,
trader status and any agreements stay in Play Console.

## Known limits of 1.0

- Sort recognises nothing from the camera in 1.0 and 1.0.1; search works. Later builds recognise items on the phone.
- No address lookup or council open-data dates; schedules are entered by hand.
- Tested on an Android 16 emulator only. Not yet on a real phone, after a reboot, or in Doze.
