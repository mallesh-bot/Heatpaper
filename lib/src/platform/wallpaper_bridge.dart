import 'dart:async';
import 'dart:convert';
import 'dart:io' show Directory, File, Platform;

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../data/store.dart';
import '../heatmap/logic.dart';
import '../heatmap/painter.dart';
import '../heatmap/palette.dart';
import '../models.dart';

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
  Timer? _debounce;
  Timer? _midnight;
  bool _winOn = false;
  int _flip = 0;

  static bool get _isWindows => !kIsWeb && (Platform.isWindows || Platform.isMacOS); // laptop wallpaper
  static bool get isSupported => !kIsWeb && (Platform.isAndroid || Platform.isWindows || Platform.isMacOS);

  /// Windows can switch the heatmap off again (restores the previous wallpaper).
  static bool get canTurnOff => _isWindows;

  /// The JSON the native wallpaper expects. Public for tests.
  static Map<String, dynamic> snapshot(AppStore store) {
    final s = store.settings;
    final p = paletteById(s.paletteId);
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
    if (_winOn) await _applyWindows();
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
  Future<void> _applyWindows() async {
    if (!_winOn) return;
    try {
      final screen = await _desktop.invokeMapMethod<String, dynamic>('screenSize');
      final w = (screen?['width'] as int?) ?? 1920;
      final h = (screen?['height'] as int?) ?? 1080;
      final s = store.settings;
      final painter = HeatmapPainter(
        settings: s,
        palette: paletteById(s.paletteId),
        today: dateOnly(DateTime.now()),
        progressOf: store.progressOf,
        layout: s.layout,
        revision: store.revision,
      );
      final png = await renderWallpaperPng(painter, Size(w.toDouble(), h.toDouble()));
      final dir = Directory(Platform.isMacOS
          ? '${Platform.environment['HOME']}/Library/Application Support/Heatpaper'
          : '${Platform.environment['LOCALAPPDATA']}\\Heatpaper');
      dir.createSync(recursive: true);
      // Alternate file names: Windows sometimes keeps showing a cached image for the same path.
      _flip ^= 1;
      final file = File('${dir.path}${Platform.pathSeparator}wallpaper_${_flip == 0 ? 'a' : 'b'}.png');
      await file.writeAsBytes(png, flush: true);
      await _desktop.invokeMethod('setWallpaper', {'path': file.path});
      final other = File('${dir.path}${Platform.pathSeparator}wallpaper_${_flip == 0 ? 'b' : 'a'}.png');
      if (other.existsSync()) other.deleteSync();
    } catch (e) {
      debugPrint('wallpaper update failed: $e');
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

  Future<void> _write() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(snapshotKey, jsonEncode(snapshot(store)));
  }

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
