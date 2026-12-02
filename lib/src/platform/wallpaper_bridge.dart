import 'dart:async';
import 'dart:convert';
import 'dart:io' show Platform;

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../data/store.dart';
import '../heatmap/logic.dart';
import '../heatmap/palette.dart';
import '../models.dart';

/// Keeps the platform wallpaper in sync with the app.
///
/// Android: writes a small snapshot that the native live wallpaper
/// (HeatmapWallpaperService.kt) reads and redraws from.
class WallpaperBridge {
  WallpaperBridge(this.store) {
    if (!isSupported) return;
    store.addListener(_schedule);
    _write();
  }

  final AppStore store;
  static const _channel = MethodChannel('heatmap/wallpaper');
  static const snapshotKey = 'heatmap_wallpaper_v1';
  Timer? _debounce;

  static bool get isSupported => !kIsWeb && Platform.isAndroid;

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
    _debounce = Timer(const Duration(milliseconds: 250), _write);
  }

  Future<void> _write() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(snapshotKey, jsonEncode(snapshot(store)));
  }

  Future<bool> isActive() async {
    if (!isSupported) return false;
    try {
      return await _channel.invokeMethod<bool>('isActive') ?? false;
    } on PlatformException {
      return false;
    }
  }

  /// Opens the system wallpaper preview with the heatmap preselected.
  Future<bool> open() async {
    if (!isSupported) return false;
    await _write();
    try {
      return await _channel.invokeMethod<bool>('open') ?? false;
    } on PlatformException {
      return false;
    }
  }
}
