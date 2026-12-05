import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart' show AppLifecycleListener;
import 'package:package_info_plus/package_info_plus.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'desktop.dart';

/// One downloadable update, picked for this device from latest.json.
class UpdateInfo {
  const UpdateInfo({
    required this.version,
    required this.build,
    required this.notes,
    required this.url,
    required this.sha256,
    required this.size,
  });

  final String version;
  final int build;
  final String notes;
  final String url;
  final String sha256;
  final int size;
}

/// Reads a latest.json manifest and returns the download for this device if it is newer.
///
/// Manifest shape (written by tools/release.py):
/// {"version":"1.0.1","build":2,"notes":"...",
///  "android":{"arm64-v8a":{"url":..,"sha256":..,"size":..}, ..., "universal":{...}},
///  "windows":{"url":..,"sha256":..,"size":..}}
@visibleForTesting
UpdateInfo? pickUpdate(
  Map<String, dynamic> manifest, {
  required int currentBuild,
  required List<String> abis,
  String platform = 'android',
}) {
  final build = (manifest['build'] as num?)?.toInt() ?? 0;
  if (build <= currentBuild) return null;
  Map<String, dynamic>? asset;
  if (platform == 'windows' || platform == 'macos') {
    asset = manifest[platform] is Map<String, dynamic> ? manifest[platform] as Map<String, dynamic> : null;
  } else {
    final android = manifest['android'] as Map<String, dynamic>?;
    if (android == null) return null;
    for (final abi in [...abis, 'universal']) {
      if (android[abi] is Map<String, dynamic>) {
        asset = android[abi] as Map<String, dynamic>;
        break;
      }
    }
  }
  if (asset == null) return null;
  final url = asset['url'] as String?;
  final sum = asset['sha256'] as String?;
  if (url == null || sum == null || !url.startsWith(RegExp(r'https?://'))) return null;
  return UpdateInfo(
    version: manifest['version'] as String? ?? '?',
    build: build,
    notes: manifest['notes'] as String? ?? '',
    url: url,
    sha256: sum.toLowerCase(),
    size: (asset['size'] as num?)?.toInt() ?? 0,
  );
}

enum UpdatePhase { idle, checking, available, downloading, installing, upToDate, failed }

/// Checks GitHub Releases for a newer version, downloads it and verifies its SHA-256.
/// Android: hands the APK to the system installer (one tap).
/// Windows: runs the new Heatpaper-Setup.exe silently; it closes and reopens the app.
class Updater extends ChangeNotifier {
  Updater();

  static const _defaultManifest = 'https://github.com/mallesh-bot/Heatpaper/releases/latest/download/latest.json';

  /// Override for local testing: --dart-define=UPDATE_URL=http://10.0.2.2:8000/latest.json
  static const manifestUrl = String.fromEnvironment('UPDATE_URL', defaultValue: _defaultManifest);
  static const _lastCheckKey = 'update_last_check';
  static const _checkEvery = Duration(hours: 6);
  static const _channel = MethodChannel('heatpaper/update');

  static bool get isSupported => !kIsWeb && (Platform.isAndroid || Platform.isWindows || Platform.isMacOS);

  /// Set for app-store builds (--dart-define=STORE=galaxy): the store installs updates, not us.
  static const store = String.fromEnvironment('STORE');

  /// False in store builds; the About row then shows only the version.
  static bool get selfUpdates => isSupported && store.isEmpty;
  static bool get _isWindows => !kIsWeb && Platform.isWindows;
  static bool get _isMac => !kIsWeb && Platform.isMacOS;

  UpdatePhase phase = UpdatePhase.idle;
  UpdateInfo? available;
  double? progress; // 0..1 while downloading
  String? error;
  String currentVersion = '';
  int currentBuild = 0;
  List<String> _abis = const [];
  String? _cacheDir;
  bool _infoLoaded = false;

  void _set(UpdatePhase p, {String? err}) {
    phase = p;
    error = err;
    notifyListeners();
  }

  Future<void> _loadInfo() async {
    if (_infoLoaded) return;
    if (_isWindows || _isMac) {
      final p = await PackageInfo.fromPlatform();
      currentVersion = p.version;
      currentBuild = int.tryParse(p.buildNumber) ?? 0;
      _cacheDir = Directory.systemTemp.path;
      _infoLoaded = true;
      notifyListeners();
      return;
    }
    final info = await _channel.invokeMapMethod<String, dynamic>('info');
    currentVersion = info?['versionName'] as String? ?? '';
    currentBuild = (info?['versionCode'] as num?)?.toInt() ?? 0;
    _abis = (info?['abis'] as List?)?.cast<String>() ?? const [];
    _cacheDir = info?['cacheDir'] as String?;
    _infoLoaded = true;
    notifyListeners();
  }

  /// Version string for the About row; safe to call on any platform.
  Future<void> loadVersion() async {
    if (isSupported) await _loadInfo();
  }

  /// Returns the update if one is available. Background checks run at most every 6 hours.
  Future<UpdateInfo?> check({bool force = false}) async {
    if (!selfUpdates) return null;
    if (phase == UpdatePhase.downloading || phase == UpdatePhase.installing) return available;
    final prefs = await SharedPreferences.getInstance();
    final now = DateTime.now().millisecondsSinceEpoch;
    if (!force) {
      final last = prefs.getInt(_lastCheckKey) ?? 0;
      if (now - last < _checkEvery.inMilliseconds) return available;
    }
    _set(UpdatePhase.checking);
    try {
      await _loadInfo();
      final client = HttpClient()..connectionTimeout = const Duration(seconds: 15);
      try {
        final req = await client.getUrl(Uri.parse(manifestUrl));
        req.headers.set(HttpHeaders.cacheControlHeader, 'no-cache');
        final res = await req.close().timeout(const Duration(seconds: 20));
        if (res.statusCode == 404) {
          // No release published yet.
          await prefs.setInt(_lastCheckKey, now);
          available = null;
          _set(UpdatePhase.upToDate);
          return null;
        }
        if (res.statusCode != 200) throw HttpException('Update server said ${res.statusCode}');
        final body = await res.transform(utf8.decoder).join();
        final manifest = jsonDecode(body) as Map<String, dynamic>;
        available = pickUpdate(manifest, currentBuild: currentBuild, abis: _abis, platform: _isWindows ? 'windows' : _isMac ? 'macos' : 'android');
      } finally {
        client.close();
      }
      await prefs.setInt(_lastCheckKey, now);
      _set(available == null ? UpdatePhase.upToDate : UpdatePhase.available);
      return available;
    } catch (e) {
      _set(UpdatePhase.failed, err: _friendly(e));
      return null;
    }
  }

  /// Downloads, verifies and opens the installer. Returns false if it failed (see [error]).
  Future<bool> install() async {
    final u = available;
    if (u == null || _cacheDir == null) return false;
    _set(UpdatePhase.downloading);
    final dir = Directory('$_cacheDir/heatpaper-updates');
    try {
      if (dir.existsSync()) dir.deleteSync(recursive: true); // drop older downloads
      dir.createSync(recursive: true);
      final file = File('${dir.path}/${_isWindows ? 'Heatpaper-Setup-${u.version}.exe' : _isMac ? 'Heatpaper-macOS-${u.version}.zip' : 'heatpaper-${u.version}.apk'}');
      // Mobile connections drop; retry a couple of times before giving up.
      for (var attempt = 1;; attempt++) {
        try {
          await _download(u, file);
          break;
        } on IOException {
          if (attempt >= 3) rethrow;
          await Future<void>.delayed(Duration(seconds: 2 * attempt));
        }
      }

      _set(UpdatePhase.installing);
      if (_isMac) {
        // Native side waits for us to quit, swaps the .app and reopens it.
        await const MethodChannel('heatpaper/desktop').invokeMethod('installMacUpdate', {'zip': file.path});
        return true;
      }
      if (_isWindows) {
        // The installer closes this app, replaces it, and starts it again.
        await Process.start(file.path, ['/VERYSILENT', '/SUPPRESSMSGBOXES', '/NORESTART'], mode: ProcessStartMode.detached);
        await Future<void>.delayed(const Duration(milliseconds: 500));
        await Desktop.quit();
        return true;
      }
      // Android asks once per app for "Install unknown apps"; wait for the user to come back.
      if (await _channel.invokeMethod<bool>('canInstall') != true) {
        await _channel.invokeMethod('openInstallPermission');
        await _nextResume();
        if (await _channel.invokeMethod<bool>('canInstall') != true) {
          throw const FormatException('Allow "Install unknown apps" for Heatpaper to update.');
        }
      }
      await _channel.invokeMethod('install', {'path': file.path});
      // The installer replaces this app; if the user cancels we're back on the dialog.
      _set(UpdatePhase.available);
      return true;
    } catch (e) {
      _set(UpdatePhase.failed, err: _friendly(e));
      return false;
    } finally {
      progress = null;
    }
  }

  Future<void> _download(UpdateInfo u, File file) async {
    progress = 0;
    notifyListeners();
    final client = HttpClient()..connectionTimeout = const Duration(seconds: 20);
    try {
      final res = await (await client.getUrl(Uri.parse(u.url))).close(); // follows GitHub's redirect
      if (res.statusCode != 200) throw HttpException('Download failed (${res.statusCode})');
      final total = res.contentLength > 0 ? res.contentLength : u.size;
      final sink = file.openWrite();
      final digestOut = _DigestSink();
      final hasher = sha256.startChunkedConversion(digestOut);
      var got = 0;
      var lastNotify = 0.0;
      try {
        await for (final chunk in res) {
          sink.add(chunk);
          hasher.add(chunk);
          got += chunk.length;
          if (total > 0) {
            progress = got / total;
            if (progress! - lastNotify > 0.01) {
              lastNotify = progress!;
              notifyListeners();
            }
          }
        }
      } finally {
        await sink.close();
      }
      hasher.close();
      if (digestOut.value.toString() != u.sha256) {
        file.deleteSync();
        throw const FormatException('The download was corrupted. Please try again.');
      }
    } finally {
      client.close();
    }
  }

  Future<void> _nextResume() {
    final done = Completer<void>();
    late final AppLifecycleListener l;
    l = AppLifecycleListener(onResume: () {
      l.dispose();
      if (!done.isCompleted) done.complete();
    });
    return done.future;
  }

  static String _friendly(Object e) {
    if (e is SocketException || e is TimeoutException) return 'No internet connection.';
    if (e is FormatException) return e.message;
    if (e is HttpException) return e.message;
    if (e is PlatformException) return e.message ?? 'Couldn\'t open the installer.';
    return 'Something went wrong ($e).';
  }
}

class _DigestSink implements Sink<Digest> {
  late Digest value;
  @override
  void add(Digest data) => value = data;
  @override
  void close() {}
}
