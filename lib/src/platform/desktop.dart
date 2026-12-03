import 'dart:io' show Platform;

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

/// Laptop-only switches, handled by windows/runner/desktop_integration.cpp
/// and macos/Runner/MainFlutterWindow.swift (DesktopIntegration).
class Desktop {
  static const _channel = MethodChannel('heatpaper/desktop');

  static bool get isWindows => !kIsWeb && Platform.isWindows;
  static bool get isMac => !kIsWeb && Platform.isMacOS;
  static bool get isDesktop => isWindows || isMac;

  /// Starts hidden in the tray / menu bar when you sign in.
  static Future<bool> startAtLogin() => _bool('getStartAtLogin');

  static Future<bool> setStartAtLogin(bool on) => _bool('setStartAtLogin', {'on': on});

  static Future<bool> _bool(String method, [Map<String, Object?>? args]) async {
    if (!isDesktop) return false;
    try {
      return await _channel.invokeMethod<bool>(method, args) ?? false;
    } on MissingPluginException {
      return false; // tests, or a runner without desktop_integration.cpp
    }
  }

  /// Closes Heatpaper for real (the window's X only hides it to the tray).
  static Future<void> quit() async {
    if (isDesktop) await _channel.invokeMethod('quit');
  }
}
