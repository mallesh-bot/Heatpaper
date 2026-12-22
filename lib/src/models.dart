// Core data types: tasks, settings and date helpers.

import 'package:flutter/painting.dart';

import 'heatmap/palette.dart';

DateTime dateOnly(DateTime d) => DateTime(d.year, d.month, d.day);

String dayKey(DateTime d) =>
    '${d.year.toString().padLeft(4, '0')}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';

DateTime parseDayKey(String k) {
  final p = k.split('-').map(int.parse).toList();
  return DateTime(p[0], p[1], p[2]);
}

DateTime addDays(DateTime d, int n) => DateTime(d.year, d.month, d.day + n);

int daysBetween(DateTime a, DateTime b) =>
    DateTime.utc(b.year, b.month, b.day).difference(DateTime.utc(a.year, a.month, a.day)).inDays;

class Task {
  Task({required this.id, required this.title, this.done = false, this.pos = 0, int? updatedAt})
      : updatedAt = updatedAt ?? DateTime.now().millisecondsSinceEpoch;

  final String id;
  String title;
  bool done;

  /// Sort key within its day (lower first). A double so a moved task can sit between two others.
  double pos;

  /// Last change, in ms since epoch. When two devices changed the same task, the later change wins.
  int updatedAt;

  Map<String, dynamic> toJson() => {'id': id, 'title': title, 'done': done, 'pos': pos, 'at': updatedAt};

  factory Task.fromJson(Map<String, dynamic> j) => Task(
        id: j['id'] as String,
        title: j['title'] as String,
        done: j['done'] as bool? ?? false,
        pos: (j['pos'] as num?)?.toDouble() ?? 0,
        updatedAt: (j['at'] as num?)?.toInt() ?? 0,
      );

  Task copy() => Task(id: id, title: title, done: done, pos: pos, updatedAt: updatedAt);
}

/// How a tick-box line starts inside a note's text.
const checkOpen = '☐ ', checkDone = '☑ ';
final checkItem = RegExp('^[☐☑] ', multiLine: true);

/// A free-form note. The first line works as its title. [remindAt] is when the user asked
/// to be reminded (the reminder itself lives in their calendar app).
class Note {
  Note({required this.id, this.heading = '', required this.text, this.remindAt, this.pinned = false, this.color = 0, int? updatedAt})
      : updatedAt = updatedAt ?? DateTime.now().millisecondsSinceEpoch;

  final String id;
  String heading; // optional; when empty the first line of [text] is the title
  String text;
  DateTime? remindAt;
  bool pinned;
  int color; // 0 = none, else noteColor() in ui/notebook.dart
  int updatedAt;

  bool get _hasHeading => heading.trim().isNotEmpty;
  String get title => _hasHeading ? heading.trim() : text.trim().split('\n').first.replaceFirst(checkItem, '').trim();
  String get body {
    if (_hasHeading) return text.trim();
    final i = text.trim().indexOf('\n');
    return i < 0 ? '' : text.trim().substring(i + 1).trim();
  }

  /// Tick-box items in the note.
  Progress get checks {
    final all = checkItem.allMatches(text);
    return (done: all.where((m) => m[0] == checkDone).length, total: all.length);
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        if (heading.isNotEmpty) 'title': heading,
        'text': text,
        if (remindAt != null) 'remind': remindAt!.millisecondsSinceEpoch,
        if (pinned) 'pin': true,
        if (color != 0) 'color': color,
        'at': updatedAt,
      };

  factory Note.fromJson(Map<String, dynamic> j) => Note(
        id: j['id'] as String,
        heading: j['title'] as String? ?? '',
        text: j['text'] as String? ?? '',
        remindAt: j['remind'] == null ? null : DateTime.fromMillisecondsSinceEpoch((j['remind'] as num).toInt()),
        pinned: j['pin'] as bool? ?? false,
        color: (j['color'] as num?)?.toInt() ?? 0,
        updatedAt: (j['at'] as num?)?.toInt() ?? 0,
      );

  Note copy() => Note(id: id, heading: heading, text: text, remindAt: remindAt, pinned: pinned, color: color, updatedAt: updatedAt);
}

enum HeatmapLayout { months, grid }

/// Where someone uses Heatpaper. Each device works on its own; "both" turns on
/// the hints for installing the other app (and Google sync once it ships).
enum DeviceUse { phone, laptop, both }

class Settings {
  Settings({
    required this.start,
    required this.end,
    this.paletteId = 'arctic',
    this.layout = HeatmapLayout.months,
    this.onboarded = false,
    this.devices = DeviceUse.both,
    this.widgetKey,
    this.widgetNotes = false,
    this.customColor = 0xFFE11D48,
  });

  DateTime start;
  DateTime end;
  String paletteId;
  HeatmapLayout layout;
  bool onboarded;
  DeviceUse devices;

  /// Private id of the iPhone widget summary (see WidgetUploader), or null when it's off.
  /// Synced, so every signed-in device keeps the widget up to date.
  String? widgetKey;

  /// Also upload note text so the iPhone notes widget can show it (off unless chosen).
  bool widgetNotes;

  /// Colour picked for the 'custom' palette (ARGB).
  int customColor;

  Palette get palette => paletteId == 'custom' ? customPalette(Color(customColor)) : paletteById(paletteId);

  factory Settings.initial(DateTime today) =>
      Settings(start: dateOnly(today), end: addDays(dateOnly(today), 179));

  Map<String, dynamic> toJson() => {
        'start': dayKey(start),
        'end': dayKey(end),
        'palette': paletteId,
        'layout': layout.name,
        'onboarded': onboarded,
        'devices': devices.name,
        'widget': widgetKey,
        'widgetNotes': widgetNotes,
        'custom': customColor,
      };

  factory Settings.fromJson(Map<String, dynamic> j) => Settings(
        start: parseDayKey(j['start'] as String),
        end: parseDayKey(j['end'] as String),
        paletteId: j['palette'] as String? ?? 'arctic',
        layout: HeatmapLayout.values.firstWhere((l) => l.name == j['layout'], orElse: () => HeatmapLayout.months),
        // Saved data from before the setup screen existed belongs to people already using the app.
        onboarded: j['onboarded'] as bool? ?? true,
        devices: DeviceUse.values.firstWhere((d) => d.name == j['devices'], orElse: () => DeviceUse.both),
        widgetKey: j['widget'] as String?,
        widgetNotes: j['widgetNotes'] as bool? ?? false,
        customColor: (j['custom'] as num?)?.toInt() ?? 0xFFE11D48,
      );
}

/// (done, total) for one day.
typedef Progress = ({int done, int total});
