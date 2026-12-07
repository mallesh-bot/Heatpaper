// Core data types: tasks, settings and date helpers.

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
      );
}

/// (done, total) for one day.
typedef Progress = ({int done, int total});
