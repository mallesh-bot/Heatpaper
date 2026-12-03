# Heatpaper

A simple daily to-do list that paints your progress as a heatmap wallpaper.
Add the few tasks that matter each day, tick them off, and the day's square fills in.

## Status
- [x] Step 1 - shared app: Today / Heatmap / Settings, stats, palettes, layouts (stored on device)
- [x] Step 2 - Android live wallpaper + APK (needs on-device test)
- [x] Auto-update (Android): app checks GitHub Releases, downloads, verifies SHA-256, one-tap install
- [ ] Step 3 - Windows tray app that sets the wallpaper
- [ ] Step 4 - macOS + iPhone widget (built on GitHub's macOS runners)
- [ ] Google sign-in sync (Firebase)

## Develop
```
flutter test                                              # logic tests
flutter test test/screenshots_test.dart --update-goldens  # regenerate screenshots/
flutter run -d windows
```

## Release an update
```
python tools/release.py 1.0.1 --notes "What changed"
```
Bumps the version, builds signed APKs, tags, pushes and creates the GitHub Release
with `latest.json`. Installed apps see it within 6 hours (or via Settings > Check for updates).

Friends install from: https://github.com/mallesh-bot/Heatpaper/releases/latest/download/Heatpaper.apk

**Signing key:** `android/key.properties` + `heatpaper-release.jks` (kept outside the repo, never commit them).
If the key is lost, installed apps can never be updated again, so keep a backup.

Test the updater locally: `python tools/release.py 1.0.1 --local http://10.0.2.2:8000`, serve
`build/release`, and run a build made with `--dart-define=UPDATE_URL=http://10.0.2.2:8000/latest.json`.
