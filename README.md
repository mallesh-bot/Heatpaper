# Heatmap (working name)

A simple daily to-do list that paints your progress as a heatmap wallpaper.
Add the few tasks that matter each day, tick them off, and the day's square fills in.

## Status
- [x] Step 1 - shared app: Today / Heatmap / Settings, stats, palettes, layouts (stored on device)
- [x] Step 2 - Android live wallpaper + APK (needs on-device test)
- [ ] Step 3 - Windows tray app that sets the wallpaper
- [ ] Step 4 - macOS + iPhone widget (built on GitHub's macOS runners)
- [ ] Google sign-in sync (Firebase)

## Develop
```
flutter test                                              # logic tests
flutter test test/screenshots_test.dart --update-goldens  # regenerate screenshots/
flutter run -d windows
```
