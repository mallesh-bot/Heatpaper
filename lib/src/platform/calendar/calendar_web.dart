import 'dart:js_interop';

import 'package:web/web.dart' as web;

/// Downloads the .ics; iPhone Safari and Android Chrome offer to add it to the calendar.
Future<bool> addToCalendar({required String id, required String title, required String details, required DateTime at, required String ics}) async {
  final blob = web.Blob([ics.toJS].toJS, web.BlobPropertyBag(type: 'text/calendar;charset=utf-8'));
  final url = web.URL.createObjectURL(blob);
  final a = web.HTMLAnchorElement()
    ..href = url
    ..download = 'heatpaper-reminder.ics';
  web.document.body!.append(a);
  a.click();
  a.remove();
  Future<void>.delayed(const Duration(minutes: 1), () => web.URL.revokeObjectURL(url));
  return true;
}
