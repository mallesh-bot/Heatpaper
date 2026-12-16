import 'calendar_io.dart' if (dart.library.js_interop) 'calendar_web.dart' as impl;

/// Puts a reminder for a note in the user's calendar app, which then does the reminding.
/// Android: opens the calendar's "new event" screen filled in. Elsewhere: opens an .ics file,
/// which Calendar / Outlook / Google Calendar offer to add. False if nothing could open it.
Future<bool> addToCalendar({required String id, required String title, String details = '', required DateTime at}) =>
    impl.addToCalendar(id: id, title: title, details: details, at: at, ics: icsEvent(id: id, title: title, details: details, at: at));

/// One calendar event, 30 minutes long, with an alert at its start.
String icsEvent({required String id, required String title, String details = '', required DateTime at, DateTime? now}) {
  String t(DateTime d) {
    final u = d.toUtc();
    String two(int n) => n.toString().padLeft(2, '0');
    return '${u.year.toString().padLeft(4, '0')}${two(u.month)}${two(u.day)}T${two(u.hour)}${two(u.minute)}${two(u.second)}Z';
  }

  String esc(String s) =>
      s.replaceAll('\\', '\\\\').replaceAll(';', r'\;').replaceAll(',', '\\,').replaceAll('\r\n', '\\n').replaceAll('\n', '\\n');
  final summary = esc(title.isEmpty ? 'Heatpaper note' : title);
  final lines = [
    'BEGIN:VCALENDAR',
    'VERSION:2.0',
    'PRODID:-//Heatpaper//Notes//EN',
    'CALSCALE:GREGORIAN',
    'METHOD:PUBLISH',
    'BEGIN:VEVENT',
    'UID:$id@heatpaper.pages.dev',
    'DTSTAMP:${t(now ?? DateTime.now())}',
    'DTSTART:${t(at)}',
    'DTEND:${t(at.add(const Duration(minutes: 30)))}',
    'SUMMARY:$summary',
    if (details.trim().isNotEmpty) 'DESCRIPTION:${esc(details.trim())}',
    'BEGIN:VALARM',
    'ACTION:DISPLAY',
    'DESCRIPTION:$summary',
    'TRIGGER:PT0M',
    'END:VALARM',
    'END:VEVENT',
    'END:VCALENDAR',
  ];
  return '${lines.map(_fold).join('\r\n')}\r\n';
}

// shortcut: folds by characters, not bytes; very long non-ASCII lines may exceed 75 octets, which calendars tolerate.
String _fold(String line) {
  if (line.length <= 73) return line;
  final out = StringBuffer(line.substring(0, 73));
  for (var i = 73; i < line.length; i += 72) {
    out.write('\r\n ${line.substring(i, i + 72 > line.length ? line.length : i + 72)}');
  }
  return out.toString();
}
