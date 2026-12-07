import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:heatmap_app/src/platform/desktop.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// The Windows side is faked here, so the real startup entry is never touched.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late bool registered;
  late List<bool> sets;

  setUp(() {
    registered = false;
    sets = [];
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(const MethodChannel('heatpaper/desktop'), (call) async {
      if (call.method == 'getStartAtLogin') return registered;
      if (call.method == 'setStartAtLogin') {
        registered = (call.arguments as Map)['on'] as bool;
        sets.add(registered);
        return true;
      }
      return null;
    });
  });

  test('a reinstall puts the startup entry back (default on)', () async {
    SharedPreferences.setMockInitialValues({});
    await Desktop.restoreStartAtLogin(onboarded: true);
    expect(sets, [true]);
  });

  test('turning it off is remembered across reinstalls', () async {
    SharedPreferences.setMockInitialValues({});
    await Desktop.setStartAtLogin(false);
    sets.clear();
    await Desktop.restoreStartAtLogin(onboarded: true);
    expect(sets, isEmpty);
    expect(registered, isFalse);
  });

  test('nothing happens when the entry is already there, or before setup', () async {
    SharedPreferences.setMockInitialValues({});
    registered = true;
    await Desktop.restoreStartAtLogin(onboarded: true);
    registered = false;
    await Desktop.restoreStartAtLogin(onboarded: false);
    expect(sets, isEmpty);
  });
}
