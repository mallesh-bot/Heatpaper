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
  Task({required this.id, required this.title, this.done = false});

  final String id;
  String title;
  bool done;

  Map<String, dynamic> toJson() => {'id': id, 'title': title, 'done': done};

  factory Task.fromJson(Map<String, dynamic> j) =>
      Task(id: j['id'] as String, title: j['title'] as String, done: j['done'] as bool? ?? false);
}

enum HeatmapLayout { months, grid }

class Settings {
  Settings({
    required this.start,
    required this.end,
    this.paletteId = 'arctic',
    this.layout = HeatmapLayout.months,
  });

  DateTime start;
  DateTime end;
  String paletteId;
  HeatmapLayout layout;

  factory Settings.initial(DateTime today) =>
      Settings(start: dateOnly(today), end: addDays(dateOnly(today), 179));

  Map<String, dynamic> toJson() => {
        'start': dayKey(start),
        'end': dayKey(end),
        'palette': paletteId,
        'layout': layout.name,
      };

  factory Settings.fromJson(Map<String, dynamic> j) => Settings(
        start: parseDayKey(j['start'] as String),
        end: parseDayKey(j['end'] as String),
        paletteId: j['palette'] as String? ?? 'arctic',
        layout: HeatmapLayout.values.firstWhere((l) => l.name == j['layout'], orElse: () => HeatmapLayout.months),
      );
}

/// (done, total) for one day.
typedef Progress = ({int done, int total});
