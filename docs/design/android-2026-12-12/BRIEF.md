# Brief: Bin Day NZ for Android — design canvas (design only, no app code yet)

You are the designer for the native Android version of Bin Day NZ, a New Zealand bin-day reminder that is already live on iOS.
The owner wants to SEE how the Android app might look before any development starts.

## Deliverable
Write ONE self-contained file `canvas.html` in this folder (the working directory). It is a design canvas:
a wide, horizontally laid-out board of Android phone screens (Pixel-style frame, 412x915 dp screens, gesture nav bar,
Android status bar with punch-hole camera), each with a short caption underneath saying what the screen does and which
Android-native pattern it uses. Reference images with relative paths `props/<name>.png` (they will be published next to the
HTML). No external fonts, scripts or CDNs: use a system font stack that starts with "Google Sans Flex", "Roboto Flex", Roboto, system-ui.
It must look good at 1440 px wide and scroll vertically into rows. Light page background, generous whitespace, a title block
at the top ("Bin Day NZ for Android — design proposal", one-paragraph summary, date 12 December 2026).

## What the iOS app is (keep the product, translate the platform)
Look at `ios/*.png` (current iOS 2.1 store screenshots) before designing. Tabs: Today (hero: rendered 3D bins of the next
collection, "Out tonight" headline, small tracked uppercase date label, next-after line, reminder status), Schedule
(month grid with lid-colour dots and day detail), Sort (camera names the bin for an item: verdict sheet with the bin prop,
"Not sure" state with Look again), Guide (what goes in each bin). Onboarding: council picker / address search, set-up complete.
Plus home-screen widget and reminders the evening before and the morning of.

Bin props (transparent PNG, matte rendered bins): props/prop-rubbish.png (red lid), prop-recycling.png (yellow lid),
prop-glass.png (blue), prop-foodScraps.png (small green caddy), prop-gardenWaste.png, prop-organics.png, prop-inorganic.png,
prop-trio.png (three bins together). USE these props as the hero objects; never draw bins with CSS.

## Brand (must keep)
Palette "Linen and clay": ground #F5F0E8 (dark #1C1916), surface #EBE4D9 (dark #27221E), ink #2B2622 (dark #F2ECE3),
muted #6F675F (dark #A69C90), line #D9D1C4, accent deep moss #35463B (dark #9DBBA6), on-accent #F5F0E8, attention #8A3322.
Lid colours: rubbish #C4573F, recycling #E0A73A-ish yellow, glass blue #2C4A6E text / #D9E3F0 tint, food scraps green
#2F5A2B text / #DCE8D2 tint. Lid colours appear only as small spheres/dots, the rendered props, or soft tints with deep text.

## Owner's taste (hard rules from earlier rounds)
- They rejected generic, "old school" app skeletons (opaque tab bar with outline icons, list rows with icon discs, cards in
  cards, pills everywhere). They choose the real thing shown calmly with one touch of magic. One hero object per screen.
- At most five type sizes per screen; small tracked uppercase labels; the plain instruction leads every screen.
- Full-chroma colour reads harsh: toned palette only. Flat CSS looks plain: give depth with soft warm shadows, subtle
  paper grain (CSS noise via SVG data-URI is fine), and the rendered props.

## Make it genuinely Android (Material 3 Expressive, Android 16), not an iOS port
Show where Android differs and why, e.g.: Material 3 Expressive navigation bar (short, pill active indicator) or a
floating toolbar; expressive shape morphing on the primary button (show it as a visual state); large top app bar that
collapses; predictive back hinted on one screen; Material You — keep brand colours rather than wallpaper colours, but
explain the choice in a caption; edge-to-edge drawing behind system bars; notifications with action buttons
("They're out", "Snooze") and a Live Update / progress-style ongoing notification for "bins out tonight" (Android 16
Live Updates); Glance home-screen widgets (small 2x2 and a 4x2) shown on a wallpaper-like linen home screen; a
Quick Settings tile is optional. Sort uses CameraX with a bottom sheet verdict (Material bottom sheet with drag handle).

## Screens (at least 9 frames)
1. Today (light) — hero, the Android way. 2. Today (dark). 3. Schedule — month view + selected day sheet.
4. Sort — camera viewfinder with item outlined + verdict bottom sheet ("Recycling bin" with prop).
5. Sort — "Not sure" state. 6. Guide. 7. Onboarding — find your address (search field, Material expressive).
8. Notification shade with the two reminders + Live Update. 9. Home screen with two Glance widgets.
Optionally 10: tablet / foldable Today in a two-pane layout.

Use realistic NZ content: Auckland Council, Tuesday collections, "Then Tuesday 23 December: Rubbish and food scraps",
reminders 7:00 pm and 7:00 am. Today is Monday 15 December 2026 in the mock ("Out tonight").

## Also write `NOTES.md`
Short: the design decisions per screen, the Android components you'd use in Jetpack Compose (Material3 1.4+/Expressive,
Glance, CameraX, WorkManager/AlarmManager exact alarms for reminders, LiteRT for the Sort model), and anything you
were unsure about. Keep it under 80 lines.

Finish by self-checking: open canvas.html mentally for broken image paths, overflow, and text that clips inside frames.
