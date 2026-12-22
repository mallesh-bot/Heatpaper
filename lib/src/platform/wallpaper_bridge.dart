import 'dart:async';
import 'dart:convert';
import 'dart:io' show Directory, File, FileMode, Platform;

import 'package:flutter/foundation.dart';
import 'package:flutter/painting.dart';
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../data/store.dart';
import '../heatmap/logic.dart';
import '../heatmap/painter.dart';
import '../models.dart';
import '../ui/notebook.dart';

/// Keeps the platform wallpaper in sync with the app.
///
/// Android: writes a small snapshot that the native live wallpaper
/// (HeatmapWallpaperService.kt) reads and redraws from.
/// Windows: draws a PNG at the screen's resolution and sets it as the desktop
/// wallpaper whenever tasks change and at midnight (desktop_integration.cpp).
class WallpaperBridge {
  WallpaperBridge(this.store) {
    if (!isSupported) return;
    store.addListener(_schedule);
    if (_isWindows) {
      _initWindows();
    } else {
      _write();
    }
  }

  final AppStore store;
  static const _channel = MethodChannel('heatmap/wallpaper');
  static const _desktop = MethodChannel('heatpaper/desktop');
  static const snapshotKey = 'heatmap_wallpaper_v1';
  static const _winOnKey = 'win_wallpaper_on';
  static const _winPrevKey = 'win_wallpaper_previous';
  static const _winDirKey = 'win_wallpaper_dir'; // index into _wallpaperDirs() that Windows accepted
  Timer? _debounce;
  Timer? _midnight;
  bool _winOn = false;
  int _flip = 0;
  Timer? _guard;
  bool _applying = false;
  String? _lastFile;
  DateTime? _lastDay;

  static bool get _isWindows => !kIsWeb && (Platform.isWindows || Platform.isMacOS); // laptop wallpaper
  static bool get isSupported => !kIsWeb && (Platform.isAndroid || Platform.isWindows || Platform.isMacOS);

  /// Windows can switch the heatmap off again (restores the previous wallpaper).
  static bool get canTurnOff => _isWindows;

  /// The JSON the native wallpaper expects. Public for tests.
  static Map<String, dynamic> snapshot(AppStore store, {DateTime? now}) {
    final s = store.settings;
    final today = dateOnly(now ?? DateTime.now());
    final todayProgress = store.progressOf(today);
    final p = s.palette;
    int argb(Color c) => c.toARGB32();
    final levels = <String, int>{};
    for (var d = s.start; !d.isAfter(s.end); d = addDays(d, 1)) {
      final l = level(store.progressOf(d));
      if (l > 0) levels[dayKey(d)] = l;
    }
    return {
      'start': dayKey(s.start),
      'end': dayKey(s.end),
      'layout': s.layout.name,
      'colors': {
        'bg': argb(p.background),
        'future': argb(p.future),
        'missed': argb(p.missed),
        'filler': argb(p.filler),
        'label': argb(p.label),
        'ring': argb(p.ring),
        'shades': [for (final c in p.shades) argb(c)],
      },
      'levels': levels,
      // Android widgets: the header block, then the app's paper, ink, faded ink and pen.
      'look': {
        'block': argb(blockColor(p)),
        for (final b in Brightness.values)
          b.name: [
            for (final s in [notebookTheme(p, b).colorScheme])
              for (final c in [s.surface, s.onSurface, s.onSurfaceVariant, s.primary]) argb(c),
          ],
      },
      // Today's count for the iPhone widget; it ignores this once the date has passed.
      'today': {'date': dayKey(today), 'done': todayProgress.done, 'total': todayProgress.total},
    };
  }

  void _schedule() {
    _debounce?.cancel();
    _debounce = Timer(Duration(milliseconds: _isWindows ? 600 : 250), _isWindows ? _applyWindows : _write);
  }

  // ---- Windows ----

  Future<void> _initWindows() async {
    final prefs = await SharedPreferences.getInstance();
    _winOn = prefs.getBool(_winOnKey) ?? false;
    _scheduleMidnight();
    // Every 2 minutes: if Windows (theme sync, a slideshow, another app) put a different
    // wallpaper back, or the day changed while the laptop slept, draw ours again.
    _guard?.cancel();
    _guard = Timer.periodic(const Duration(minutes: 2), (_) => _ensureWindows());
    if (_winOn) await _applyWithRetry();
  }

  /// Right after sign-in the desktop may not be ready, and Windows can still apply the
  /// theme's wallpaper after us, so keep trying for a few minutes.
  Future<void> _applyWithRetry() async {
    for (final wait in const [0, 5, 20, 60, 180]) {
      if (wait > 0) await Future<void>.delayed(Duration(seconds: wait));
      if (!_winOn) return;
      if (await _applyWindows()) {
        if (wait >= 20) return; // late enough that the sign-in theme has settled
      }
    }
  }

  Future<void> _ensureWindows() async {
    if (!_winOn || _applying) return;
    try {
      final current = await _desktop.invokeMethod<String>('getWallpaper') ?? '';
      final ours = _lastFile != null && current.toLowerCase() == _lastFile!.toLowerCase() && File(_lastFile!).existsSync();
      final sameDay = _lastDay != null && dateOnly(DateTime.now()) == _lastDay;
      if (!ours || !sameDay) {
        _log('wallpaper was "${ours ? 'ours' : current}", day current: $sameDay; redrawing');
        await _applyWindows();
      }
    } catch (e) {
      _log('check failed: $e');
    }
  }

  void _log(String msg) {
    debugPrint(msg);
    try {
      final dir = _appDir()..createSync(recursive: true);
      final f = File('${dir.path}${Platform.pathSeparator}heatpaper.log');
      if (f.existsSync() && f.lengthSync() > 200000) f.deleteSync();
      f.writeAsStringSync('${DateTime.now().toIso8601String()} $msg\n', mode: FileMode.append);
    } catch (_) {}
  }

  static Directory _appDir() => Directory(Platform.isMacOS
      ? '${Platform.environment['HOME']}/Library/Application Support/Heatpaper'
      : '${Platform.environment['LOCALAPPDATA']}${Platform.pathSeparator}Heatpaper');

  /// Where the wallpaper image can live, best first. Some Windows setups silently ignore
  /// wallpapers stored under AppData (except Temp), so Pictures comes first and each
  /// apply is checked; if Windows didn't show it, the next folder is tried.
  static List<Directory> _wallpaperDirs() {
    if (!Platform.isWindows) return [_appDir()];
    final env = Platform.environment;
    final sep = Platform.pathSeparator;
    return [
      if (env['USERPROFILE'] != null && Directory('${env['USERPROFILE']}${sep}Pictures').existsSync())
        Directory('${env['USERPROFILE']}${sep}Pictures${sep}Heatpaper'),
      Directory('${env['LOCALAPPDATA']}${sep}Temp${sep}Heatpaper'),
      _appDir(),
    ];
  }

  int _dirIndex = 0;

  Directory _wallpaperDir() {
    final dirs = _wallpaperDirs();
    return dirs[_dirIndex.clamp(0, dirs.length - 1)];
  }

  /// The image Windows actually displays; it is rewritten every time a wallpaper really applies.
  static File get _shownWallpaper => File(
      '${Platform.environment['APPDATA']}${Platform.pathSeparator}Microsoft${Platform.pathSeparator}Windows'
      '${Platform.pathSeparator}Themes${Platform.pathSeparator}TranscodedWallpaper');

  static DateTime? _shownStamp() {
    try {
      final f = _shownWallpaper;
      return f.existsSync() ? f.lastModifiedSync() : null;
    } catch (_) {
      return null;
    }
  }

  /// Waits a few seconds for Windows to redraw the desktop with the new image.
  /// Returns null when it can't tell (no TranscodedWallpaper on this system).
  static Future<bool?> _windowsShowed(DateTime? before) async {
    if (before == null) return null;
    for (var i = 0; i < 10; i++) {
      await Future<void>.delayed(const Duration(milliseconds: 500));
      final now = _shownStamp();
      if (now != null && now != before) return true;
    }
    return false;
  }

  void _scheduleMidnight() {
    _midnight?.cancel();
    final now = DateTime.now();
    final next = DateTime(now.year, now.month, now.day + 1, 0, 0, 10);
    _midnight = Timer(next.difference(now), () {
      _applyWindows();
      _scheduleMidnight();
    });
  }

  /// Draws today's heatmap at screen size and makes it the desktop wallpaper.
  /// Returns true when Windows accepted it.
  Future<bool> _applyWindows() async {
    if (!_winOn) return false;
    if (_applying) return false;
    _applying = true;
    try {
      final screen = await _desktop.invokeMapMethod<String, dynamic>('screenSize');
      final w = (screen?['width'] as int?) ?? 1920;
      final h = (screen?['height'] as int?) ?? 1080;
      final s = store.settings;
      final painter = HeatmapPainter(
        settings: s,
        palette: s.palette,
        today: dateOnly(DateTime.now()),
        progressOf: store.progressOf,
        layout: s.layout,
        revision: store.revision,
      );
      final png = await renderWallpaperPng(painter, Size(w.toDouble(), h.toDouble()));
      final dirs = _wallpaperDirs();
      final prefs = await SharedPreferences.getInstance();
      _dirIndex = (prefs.getInt(_winDirKey) ?? 0).clamp(0, dirs.length - 1);
      // Try the remembered folder first, then the others.
      for (var tries = 0; tries < dirs.length; tries++) {
        final dir = _wallpaperDir();
        dir.createSync(recursive: true);
        // Alternate file names: Windows sometimes keeps showing a cached image for the same path.
        _flip ^= 1;
        // macOS caches the image per path, so going back to a used name can show an old picture.
        final name = Platform.isMacOS ? '${DateTime.now().millisecondsSinceEpoch}' : (_flip == 0 ? 'a' : 'b');
        final file = File('${dir.path}${Platform.pathSeparator}wallpaper_$name.png');
        await file.writeAsBytes(png, flush: true);
        final before = Platform.isWindows ? _shownStamp() : null;
        final ok = await _desktop.invokeMethod<bool>('setWallpaper', {'path': file.path}) ?? false;
        final showed = ok && Platform.isWindows ? await _windowsShowed(before) : ok;
        if (showed != false) {
          _lastFile = file.path;
          _lastDay = dateOnly(DateTime.now());
          for (final f in dir.listSync().whereType<File>()) {
            final n = f.uri.pathSegments.last;
            if (n.startsWith('wallpaper_') && n.endsWith('.png') && f.path != file.path) f.deleteSync();
          }
          await prefs.setInt(_winDirKey, _dirIndex);
          _cleanOtherDirs(dirs, dir);
          return true;
        }
        _log(ok ? 'Windows ignored the wallpaper in ${dir.path}; trying the next folder'
                : 'Windows refused the wallpaper in ${dir.path}; trying the next folder');
        if (file.existsSync()) file.deleteSync();
        _dirIndex = (_dirIndex + 1) % dirs.length;
      }
      _log('no folder worked; will retry');
      return false;
    } catch (e) {
      _log('wallpaper update failed: $e');
      return false;
    } finally {
      _applying = false;
    }
  }

  /// Removes our old wallpaper images from folders we no longer use.
  void _cleanOtherDirs(List<Directory> dirs, Directory keep) {
    for (final d in dirs) {
      if (d.path == keep.path || !d.existsSync()) continue;
      for (final n in const ['wallpaper_a.png', 'wallpaper_b.png']) {
        try {
          final f = File('${d.path}${Platform.pathSeparator}$n');
          if (f.existsSync()) f.deleteSync();
        } catch (_) {}
      }
    }
  }

  Future<void> _setWindowsOn(bool on) async {
    final prefs = await SharedPreferences.getInstance();
    if (on && !_winOn) {
      // Remember what was there so "Turn off" can put it back.
      final prev = await _desktop.invokeMethod<String>('getWallpaper') ?? '';
      if (!prev.contains('Heatpaper') || !prev.contains('wallpaper_')) await prefs.setString(_winPrevKey, prev);
    }
    _winOn = on;
    await prefs.setBool(_winOnKey, on);
    if (on) {
      await _applyWindows();
    } else {
      final prev = prefs.getString(_winPrevKey) ?? '';
      await _desktop.invokeMethod('setWallpaper', {'path': prev.isNotEmpty && File(prev).existsSync() ? prev : ''});
    }
  }

  /// Windows only: stop updating and restore the wallpaper from before.
  Future<void> turnOff() async {
    if (_isWindows) await _setWindowsOn(false);
  }

  /// Android: the live wallpaper and the Home Screen widgets (HeatpaperWidgets.kt) read these.
  Future<void> _write() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(snapshotKey, jsonEncode(snapshot(store)));
    await prefs.setString(notesKey, jsonEncode(notesSnapshot(store)));
    await prefs.setString(tasksKey, jsonEncode(tasksSnapshot(store)));
    try {
      await const MethodChannel('heatpaper/widgets').invokeMethod('refresh');
    } on MissingPluginException {
      // tests
    }
  }

  static const notesKey = 'heatpaper_notes_v1';
  static const tasksKey = 'heatpaper_tasks_v1';

  /// What the Android tasks widget shows: today's tasks in order. Stays on the phone.
  static Map<String, dynamic> tasksSnapshot(AppStore store, {DateTime? now}) {
    final today = dateOnly(now ?? DateTime.now());
    return {
      'date': dayKey(today),
      'tasks': [for (final t in store.tasksFor(today)) {'t': t.title, 'd': t.done}],
    };
  }

  /// What the notes widgets show: the newest notes, title and first body line, plus any reminder.
  static List<Map<String, dynamic>> notesSnapshot(AppStore store, {int max = 20}) => [
        for (final n in store.notes.take(max))
          {
            't': n.title.length > 120 ? n.title.substring(0, 120) : n.title,
            'b': n.body.split('\n').first.length > 160 ? n.body.split('\n').first.substring(0, 160) : n.body.split('\n').first,
            if (n.remindAt != null) 'r': n.remindAt!.millisecondsSinceEpoch,
            if (n.color != 0) 'c': noteColor(store.settings.palette, n.color).toARGB32(),
          },
      ];

  Future<bool> isActive() async {
    if (!isSupported) return false;
    if (_isWindows) {
      try {
        final prefs = await SharedPreferences.getInstance();
        return prefs.getBool(_winOnKey) ?? false;
      } catch (_) {
        return false;
      }
    }
    try {
      return await _channel.invokeMethod<bool>('isActive') ?? false;
    } on PlatformException {
      return false;
    }
  }

  /// Android: opens the system wallpaper preview with the heatmap preselected.
  /// Windows: turns the heatmap wallpaper on.
  Future<bool> open() async {
    if (!isSupported) return false;
    if (_isWindows) {
      await _setWindowsOn(true);
      return true;
    }
    await _write();
    try {
      return await _channel.invokeMethod<bool>('open') ?? false;
    } on PlatformException {
      return false;
    }
  }
}
