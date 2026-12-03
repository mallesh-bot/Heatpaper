import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../models.dart';

/// All app data, stored on the device. Firebase sync will mirror this later.
class AppStore extends ChangeNotifier {
  AppStore._(this._prefs, this.settings, this._days);

  static const _key = 'heatmap_data_v1';

  /// Bump when the saved JSON changes shape, and migrate older data in [load].
  /// App updates keep this data, so every version must be able to read older ones.
  static const schema = 1;

  final SharedPreferences? _prefs;
  Settings settings;
  final Map<String, List<Task>> _days;
  int revision = 0;
  Timer? _saveTimer;
  int _idCounter = 0;

  /// Unique even when called many times within one clock tick (Windows' clock is coarse).
  String _newId() => '${DateTime.now().microsecondsSinceEpoch}_${_idCounter++}';

  static Future<AppStore> load({DateTime? now}) async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString(_key);
    final today = now ?? DateTime.now();
    if (raw == null) return AppStore._(prefs, Settings.initial(today), {});
    final j = jsonDecode(raw) as Map<String, dynamic>;
    final days = <String, List<Task>>{};
    (j['days'] as Map<String, dynamic>? ?? {}).forEach((k, v) {
      days[k] = (v as List).map((t) => Task.fromJson(t as Map<String, dynamic>)).toList();
    });
    return AppStore._(prefs, Settings.fromJson(j['settings'] as Map<String, dynamic>), days);
  }

  /// In-memory store for tests.
  @visibleForTesting
  factory AppStore.memory(Settings s, [Map<String, List<Task>>? days]) => AppStore._(null, s, days ?? {});

  List<Task> tasksFor(DateTime d) => List.unmodifiable(_days[dayKey(d)] ?? const []);

  Progress progressOf(DateTime d) {
    final t = _days[dayKey(d)];
    if (t == null || t.isEmpty) return (done: 0, total: 0);
    return (done: t.where((x) => x.done).length, total: t.length);
  }

  void addTask(DateTime d, String title) {
    title = title.trim();
    if (title.isEmpty) return;
    (_days[dayKey(d)] ??= []).add(Task(id: _newId(), title: title));
    _changed();
  }

  void toggle(DateTime d, String id) {
    final t = _find(d, id);
    if (t == null) return;
    t.done = !t.done;
    _changed();
  }

  void rename(DateTime d, String id, String title) {
    final t = _find(d, id);
    title = title.trim();
    if (t == null || title.isEmpty) return;
    t.title = title;
    _changed();
  }

  /// Returns the removed task and its index so the UI can offer Undo.
  (Task, int)? remove(DateTime d, String id) {
    final list = _days[dayKey(d)];
    if (list == null) return null;
    final i = list.indexWhere((x) => x.id == id);
    if (i < 0) return null;
    final t = list.removeAt(i);
    if (list.isEmpty) _days.remove(dayKey(d));
    _changed();
    return (t, i);
  }

  void restore(DateTime d, Task t, int index) {
    final list = _days[dayKey(d)] ??= [];
    list.insert(index.clamp(0, list.length), t);
    _changed();
  }

  /// [newIndex] is the final position after removal (as given by onReorderItem).
  void reorder(DateTime d, int oldIndex, int newIndex) {
    final list = _days[dayKey(d)];
    if (list == null) return;
    list.insert(newIndex.clamp(0, list.length - 1), list.removeAt(oldIndex));
    _changed();
  }

  /// Copy unfinished tasks from the previous day that had tasks.
  int carryOverUnfinished(DateTime d) {
    for (var p = addDays(d, -1); !p.isBefore(addDays(d, -14)); p = addDays(p, -1)) {
      final prev = _days[dayKey(p)];
      if (prev == null || prev.isEmpty) continue;
      final todo = prev.where((t) => !t.done).toList();
      final existing = (_days[dayKey(d)] ?? []).map((t) => t.title).toSet();
      var n = 0;
      for (final t in todo) {
        if (existing.contains(t.title)) continue;
        (_days[dayKey(d)] ??= []).add(Task(id: _newId(), title: t.title));
        n++;
      }
      if (n > 0) _changed();
      return n;
    }
    return 0;
  }

  void updateSettings(void Function(Settings s) f) {
    f(settings);
    if (settings.end.isBefore(settings.start)) settings.end = settings.start;
    _changed();
  }

  void resetAll(DateTime today) {
    _days.clear();
    settings = Settings.initial(today);
    _changed();
  }

  Task? _find(DateTime d, String id) {
    final list = _days[dayKey(d)];
    if (list == null) return null;
    for (final t in list) {
      if (t.id == id) return t;
    }
    return null;
  }

  void _changed() {
    revision++;
    notifyListeners();
    _saveTimer?.cancel();
    _saveTimer = Timer(const Duration(milliseconds: 300), save);
  }

  Future<void> save() async {
    final prefs = _prefs;
    if (prefs == null) return;
    await prefs.setString(
      _key,
      jsonEncode({
        'schema': schema,
        'settings': settings.toJson(),
        'days': {for (final e in _days.entries) e.key: e.value.map((t) => t.toJson()).toList()},
      }),
    );
  }
}
