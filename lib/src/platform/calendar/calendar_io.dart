import 'dart:io';

import 'package:flutter/services.dart';

const _channel = MethodChannel('heatpaper/calendar');

Future<bool> addToCalendar({required String id, required String title, required String details, required DateTime at, required String ics}) async {
  try {
    if (Platform.isAndroid) {
      return await _channel.invokeMethod<bool>('add', {'title': title, 'details': details, 'begin': at.millisecondsSinceEpoch}) ?? false;
    }
    final safe = id.replaceAll(RegExp(r'[^A-Za-z0-9_]'), '_');
    final file = File('${Directory.systemTemp.path}${Platform.pathSeparator}heatpaper_reminder_$safe.ics');
    await file.writeAsString(ics);
    if (Platform.isWindows) {
      await Process.run('explorer', [file.path]); // opens it in the default calendar app
      return true;
    }
    if (Platform.isMacOS) return (await Process.run('open', [file.path])).exitCode == 0;
    return false;
  } catch (_) {
    return false;
  }
}
