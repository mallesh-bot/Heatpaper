import 'dart:io' show Platform;

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Laptop-only switches, handled by windows/runner/desktop_integration.cpp
/// and macos/Runner/MainFlutterWindow.swift (DesktopIntegration).
class Desktop {
  static const _channel = MethodChannel('heatpaper/desktop');

  static bool get isWindows => !kIsWeb && Platform.isWindows;
  static bool get isMac => !kIsWeb && Platform.isMacOS;
  static bool get isDesktop => isWindows || isMac;

  /// Microsoft Store build (--dart-define=STORE=msstore): Windows starts it through the package's
  /// startup task (pubspec.yaml msix_config), switched in Settings → Apps → Startup, not the Run key.
  static bool get managesStartup => isDesktop && const String.fromEnvironment('STORE') != 'msstore';

  /// Starts hidden in the tray / menu bar when you sign in.
  static Future<bool> startAtLogin() => _bool('getStartAtLogin');

  static const _startPref = 'start_at_login';

  /// Turns starting at sign-in on or off, and remembers the choice.
  static Future<bool> setStartAtLogin(bool on) async {
    if (!managesStartup) return false;
    final ok = await _bool('setStartAtLogin', {'on': on});
    if (isDesktop) await (await SharedPreferences.getInstance()).setBool(_startPref, on);
    return ok;
  }

  /// Uninstalling removes the startup entry but keeps your tasks and settings, so a reinstall
  /// skips setup and would never start with Windows again. Put the entry back if the remembered
  /// choice (or, from before it was remembered, setup's default: on) says so.
  static Future<void> restoreStartAtLogin({required bool onboarded}) async {
    if (!managesStartup || !onboarded) return;
    final want = (await SharedPreferences.getInstance()).getBool(_startPref) ?? true;
    if (want && !await startAtLogin()) await _bool('setStartAtLogin', {'on': true});
  }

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
