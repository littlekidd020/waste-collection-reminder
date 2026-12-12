# Bin Day NZ for Android
12 December 2026 · Static Pixel studies, 412 × 915 dp

Use Jetpack Compose with Material 3 1.4+ and opt in to Expressive APIs where needed.
Draw edge to edge with system bar insets for controls. Use fixed light and dark colour schemes
to keep lid meanings stable across wallpapers. The physical bins carry the strongest colour.

1. Today light — Scaffold and NavigationBar with a short selected indicator. Group the
   two props into one composition. Keep the following collection and alarms below it.
2. Today dark — Change the ground, rim light and type contrast. Keep the same lid colours.
3. Schedule — LargeTopAppBar with exitUntilCollapsedScrollBehavior, a seven-column
   calendar and BottomSheetScaffold. Ring today and fill the selected date. Announce bin names.
4. Sort — CameraX PreviewView and ImageAnalysis feed an on-device LiteRT classifier.
   Show a ModalBottomSheet with separate jar and lid advice. The outline needs segmentation
   or equivalent localisation. The two viewfinder stills are embedded from the supplied iOS shots.
5. Not sure — Withhold the verdict. Offer manual lookup or retry with ButtonDefaults.shapes
   transitioning from round to softly squared on press. Tune confidence on NZ examples.
6. Guide — HorizontalPager with a text alternative for each lid dot. Predictive back here
   assumes Today is the previous destination. Let Navigation Compose handle the gesture.
7. Address — SearchBar, editable council selection and a confirmation action. Map is illustrative.
   Verify Auckland address coverage and holiday exceptions. Retain manual schedule entry.
8. Shade — Two different delivery times shown together for comparison. Use notification
   actions to snooze or cancel the outstanding reminder once the bins are out.
   Request notification permission. Prefer inexact AlarmManager alarms, with exact alarms
   only when eligible and authorised. WorkManager handles deferred schedule refresh.
   Recalculate in local time after schedule changes, reboot and timezone changes.
   Android 16 Live Update study assumes an active, user-started two-bin checklist.
   An upcoming collection alone is ineligible. Use standard notifications by default.
   https://developer.android.com/develop/ui/views/notifications/live-update
9. Home — GlanceAppWidget with responsive sizes for 2×2 and 4×2. Refresh at day changes
   and after edits. Actual grid dimensions, rounding and shade layout depend on the device.

## Mock data
The mocks use Monday 14 December 2026.
