import 'dart:async';
import 'dart:convert';
import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart' show AppLifecycleListener;
import 'package:http/http.dart' as http;

import '../data/store.dart';
import 'wallpaper_bridge.dart';

/// Keeps the iPhone widget's summary on Heatpaper's site current.
///
/// iPhones only allow widgets from App Store apps, so the free widget runs in the
/// Scriptable app (assets/scriptable_widget.js) and reads the summary from
/// `https://heatpaper.pages.dev/api/widget/<key>` (functions/api/widget/[key].js).
/// The summary is the same one the Android wallpaper uses: goal dates, colours, a level
/// per productive day and today's counts, never task names (note titles only once the person
/// turns on "Show notes on the widget"). Any device with the key (it
/// syncs with Google) uploads it after changes, so a laptop in the tray keeps it fresh.
class WidgetUploader {
  WidgetUploader(this.store, {http.Client? client, this.delay = const Duration(seconds: 4)})
      : _client = client ?? http.Client() {
    store.addListener(_schedule);
    _schedule();
    // "today" in the summary moves on at midnight even when nothing else changes.
    _tick = Timer.periodic(const Duration(minutes: 30), (_) => upload());
    // Leaving the app (Safari suspends the page) must not lose a change still waiting out the delay.
    _life = AppLifecycleListener(onHide: _flush, onPause: _flush, onResume: _flush);
  }

  static const base = 'https://heatpaper.pages.dev/api/widget/';
  static const scriptablePage = 'https://apps.apple.com/app/scriptable/id1405459188';
  static const _keyPlaceholder = '__HEATPAPER_KEY__';

  final AppStore store;
  final http.Client _client;
  final Duration delay;
  Timer? _debounce;
  Timer? _tick;
  late final AppLifecycleListener _life;
  String? _sent; // key + body of the last successful upload
  String? _template;

  bool get isOn => store.settings.widgetKey != null;

  void _schedule() {
    if (!isOn) return;
    _debounce?.cancel();
    _debounce = Timer(delay, upload);
  }

  void _flush() {
    _debounce?.cancel();
    unawaited(upload());
  }

  /// Uploads the summary if it changed since the last upload. True when the site has it.
  Future<bool> upload() async {
    final key = store.settings.widgetKey;
    if (key == null) return false;
    final body = jsonEncode({
      ...WallpaperBridge.snapshot(store),
      if (store.settings.widgetNotes) 'notes': WallpaperBridge.notesSnapshot(store, max: 12),
    });
    if (_sent == '$key$body') return true;
    try {
      final r = await _client
          .put(Uri.parse('$base$key'), headers: {'content-type': 'application/json'}, body: body)
          .timeout(const Duration(seconds: 20));
      if (r.statusCode == 200) {
        _sent = '$key$body';
        return true;
      }
      debugPrint('widget upload: ${r.statusCode} ${r.body}');
    } catch (e) {
      debugPrint('widget upload failed: $e'); // offline: the 30-minute tick tries again
    }
    return false;
  }

  /// Makes the widget's private key (if there isn't one yet) and starts uploading.
  void turnOn() {
    if (isOn) return;
    store.updateSettings((s) => s.widgetKey = newKey());
    unawaited(upload());
  }

  /// Stops uploading on every device and deletes the summary from the site.
  Future<void> turnOff() async {
    final key = store.settings.widgetKey;
    if (key == null) return;
    store.updateSettings((s) => s.widgetKey = null);
    _sent = null;
    try {
      await _client.delete(Uri.parse('$base$key')).timeout(const Duration(seconds: 20));
    } catch (_) {
      // unreachable now: the site forgets unused summaries after 180 days
    }
  }

  /// Loads the Scriptable script once, so copying it can happen right inside a tap
  /// (Safari only allows clipboard writes there).
  Future<void> preload() async {
    _template ??= await rootBundle.loadString('assets/scriptable_widget.js');
  }

  /// The script for Scriptable with this person's key filled in; null until [preload] is done.
  String? script() {
    final key = store.settings.widgetKey;
    if (key == null || _template == null) return null;
    return _template!.replaceAll(_keyPlaceholder, key);
  }

  /// Copies the script (turning the widget on first). Call straight from the button tap.
  bool copyScript() {
    turnOn();
    final s = script();
    if (s == null) return false;
    Clipboard.setData(ClipboardData(text: s));
    return true;
  }

  static String newKey() {
    final r = Random.secure();
    return List.generate(16, (_) => r.nextInt(256).toRadixString(16).padLeft(2, '0')).join();
  }

  void dispose() {
    store.removeListener(_schedule);
    _debounce?.cancel();
    _tick?.cancel();
    _life.dispose();
  }
}
