import 'dart:io' show Platform;

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

/// Windows-only switches handled by windows/runner/desktop_integration.cpp.
class Desktop {
  static const _channel = MethodChannel('heatpaper/desktop');

  static bool get isWindows => !kIsWeb && Platform.isWindows;

  /// Starts hidden in the tray when you sign in to Windows.
  static Future<bool> startAtLogin() => _bool('getStartAtLogin');

  static Future<bool> setStartAtLogin(bool on) => _bool('setStartAtLogin', {'on': on});

  static Future<bool> _bool(String method, [Map<String, Object?>? args]) async {
    if (!isWindows) return false;
    try {
      return await _channel.invokeMethod<bool>(method, args) ?? false;
    } on MissingPluginException {
      return false; // tests, or a runner without desktop_integration.cpp
    }
  }

  /// Closes Heatpaper for real (the window's X only hides it to the tray).
  static Future<void> quit() async {
    if (isWindows) await _channel.invokeMethod('quit');
  }
}
