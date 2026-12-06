# Heatpaper

A simple daily to-do list that paints your progress as a heatmap wallpaper.
Add the few tasks that matter each day, tick them off, and the day's square fills in.

## Status
- [x] Step 1 - shared app: Today / Heatmap / Settings, stats, palettes, layouts (stored on device)
- [x] Step 2 - Android live wallpaper + APK (needs on-device test)
- [x] Auto-update (Android): app checks GitHub Releases, downloads, verifies SHA-256, one-tap install
- [x] First-run setup: phone, laptop or both; goal length; look; wallpaper
- [x] Step 3 - Windows app: tray, start with Windows, desktop wallpaper, installer, self-update
- [ ] Step 4a - macOS app (menu bar, wallpaper, self-update) - built on GitHub's macOS runners, untested on a real Mac
- [ ] Step 4b - iPhone widget + SideStore guide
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

Store builds: `release.py` also writes `build/store/Heatpaper-<version>-galaxy.apk` for the
Galaxy Store (no self-updater; built with `-P store=galaxy --dart-define=STORE=galaxy`).
Listing text and screenshots are in `store/galaxy/`.

Website and privacy policy: `docs/` (Cloudflare Pages, https://heatpaper.pages.dev/; the old GitHub Pages address redirects there).

Friends install from:
- Android: https://github.com/mallesh-bot/Heatpaper/releases/latest/download/Heatpaper.apk
- Windows: https://github.com/mallesh-bot/Heatpaper/releases/latest/download/Heatpaper-Setup.exe
- Mac: https://github.com/mallesh-bot/Heatpaper/releases/latest/download/Heatpaper-macOS.zip
  (built by `.github/workflows/macos.yml` a few minutes after each release)

Each device works on its own. Someone using only a phone or only a laptop installs just that one;
"Phone and laptop" users install both (Google sync to share tasks is the next step).

The Windows installer needs Inno Setup: `winget install JRSoftware.InnoSetup`.

**Signing key:** `android/key.properties` + `heatpaper-release.jks` (kept outside the repo, never commit them).
If the key is lost, installed apps can never be updated again, so keep a backup.

Test the updater locally: `python tools/release.py 1.0.1 --local http://10.0.2.2:8000`, serve
`build/release`, and run a build made with `--dart-define=UPDATE_URL=http://10.0.2.2:8000/latest.json`.
