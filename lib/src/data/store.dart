import 'dart:async';
import 'dart:convert';
import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../models.dart';

/// All app data, stored on the device. Google sync (lib/src/sync) mirrors it through
/// [toSyncJson] and [merge].
class AppStore extends ChangeNotifier {
  AppStore._(this._prefs, this.settings, this._days, this._deleted, this.settingsAt, [Map<String, Note>? notes])
      : _notes = notes ?? {};

  static const _key = 'heatmap_data_v1';

  /// Bump when the saved JSON changes shape, and migrate older data in [load].
  /// App updates keep this data, so every version must be able to read older ones.
  /// 2: tasks carry `pos` and `at`; deleted task ids are remembered for sync.
  /// 3: notes (deleted note ids share the `deleted` map).
  static const schema = 3;

  /// How long a deleted task is remembered, so a device that was offline doesn't bring it back.
  static const _forgetDeletedAfter = Duration(days: 90);

  final SharedPreferences? _prefs;
  Settings settings;
  final Map<String, List<Task>> _days;
  final Map<String, Note> _notes;

  /// Deleted task id -> when it was deleted (ms).
  final Map<String, int> _deleted;

  /// When the synced settings (range, palette, layout) last changed (ms).
  int settingsAt;

  int revision = 0;

  /// Bumped only by edits made on this device (not by merging in another device's data),
  /// so sync knows when there is something to upload.
  final localEdits = ValueNotifier<int>(0);

  Timer? _saveTimer;
  int _idCounter = 0;
  static final _rand = Random();

  /// Unique across devices, even when called many times within one clock tick.
  String _newId() =>
      '${DateTime.now().microsecondsSinceEpoch}_${_idCounter++}_${_rand.nextInt(0x7fffffff).toRadixString(36)}';

  static int _now() => DateTime.now().millisecondsSinceEpoch;

  static Future<AppStore> load({DateTime? now}) async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString(_key);
    final today = now ?? DateTime.now();
    if (raw == null) return AppStore._(prefs, Settings.initial(today), {}, {}, 0);
    final j = jsonDecode(raw) as Map<String, dynamic>;
    final days = _daysFromJson(j['days']);
    return AppStore._(
      prefs,
      Settings.fromJson(j['settings'] as Map<String, dynamic>),
      days,
      _deletedFromJson(j['deleted']),
      (j['settingsAt'] as num?)?.toInt() ?? 0,
      _notesFromJson(j['notes']),
    );
  }

  static Map<String, Note> _notesFromJson(Object? raw) => {
    for (final n in (raw as List? ?? const []).map((n) => Note.fromJson(n as Map<String, dynamic>))) n.id: n,
  };

  static Map<String, List<Task>> _daysFromJson(Object? raw) {
    final days = <String, List<Task>>{};
    (raw as Map<String, dynamic>? ?? {}).forEach((k, v) {
      final list = (v as List).map((t) => Task.fromJson(t as Map<String, dynamic>)).toList();
      // Data from before schema 2 has no positions: keep the order it was saved in.
      for (var i = 1; i < list.length; i++) {
        if (list[i].pos <= list[i - 1].pos) {
          for (var n = 0; n < list.length; n++) {
            list[n].pos = n.toDouble();
          }
          break;
        }
      }
      if (list.isNotEmpty) days[k] = list;
    });
    return days;
  }

  static Map<String, int> _deletedFromJson(Object? raw) => {
    for (final e in (raw as Map<String, dynamic>? ?? {}).entries) e.key: (e.value as num).toInt(),
  };

  /// Throwaway in-memory store (sync uses one to check whether the Drive copy is missing anything).
  factory AppStore.scratch() => AppStore._(null, Settings.initial(DateTime.now()), {}, {}, 0);

  /// In-memory store for tests.
  @visibleForTesting
  factory AppStore.memory(Settings s, [Map<String, List<Task>>? days]) {
    final d = days ?? {};
    for (final list in d.values) {
      for (var i = 0; i < list.length; i++) {
        list[i].pos = i.toDouble();
      }
    }
    return AppStore._(null, s, d, {}, 0);
  }

  List<Task> tasksFor(DateTime d) => List.unmodifiable(_days[dayKey(d)] ?? const []);

  Progress progressOf(DateTime d) {
    final t = _days[dayKey(d)];
    if (t == null || t.isEmpty) return (done: 0, total: 0);
    return (done: t.where((x) => x.done).length, total: t.length);
  }

  // ---- Notes ----

  /// Pinned first, then newest change first.
  List<Note> get notes => _notes.values.toList()
    ..sort((a, b) => a.pinned != b.pinned ? (a.pinned ? -1 : 1) : b.updatedAt.compareTo(a.updatedAt));

  Note? noteById(String id) => _notes[id];

  /// Adds or edits a note. Empty heading and text delete it. Returns the saved note (null if deleted or empty).
  Note? saveNote({
    String? id,
    String heading = '',
    required String text,
    DateTime? remindAt,
    bool pinned = false,
    int color = 0,
  }) {
    final existing = id == null ? null : _notes[id];
    if (heading.trim().isEmpty && text.trim().isEmpty) {
      if (existing != null) removeNote(existing.id);
      return null;
    }
    final n = existing ?? Note(id: _newId(), text: text);
    if (existing != null &&
        existing.heading == heading &&
        existing.text == text &&
        existing.remindAt == remindAt &&
        existing.pinned == pinned &&
        existing.color == color) {
      return existing;
    }
    n
      ..heading = heading
      ..text = text
      ..remindAt = remindAt
      ..pinned = pinned
      ..color = color
      ..updatedAt = _now();
    _notes[n.id] = n;
    _changed();
    return n;
  }

  Note? removeNote(String id) {
    final n = _notes.remove(id);
    if (n == null) return null;
    _deleted[id] = _now();
    _changed();
    return n;
  }

  void restoreNote(Note n) {
    _deleted.remove(n.id);
    n.updatedAt = _now();
    _notes[n.id] = n;
    _changed();
  }

  double _nextPos(List<Task> list) => list.isEmpty ? 0 : list.last.pos + 1;

  void addTask(DateTime d, String title) {
    title = title.trim();
    if (title.isEmpty) return;
    final list = _days[dayKey(d)] ??= [];
    list.add(Task(id: _newId(), title: title, pos: _nextPos(list)));
    _changed();
  }

  void toggle(DateTime d, String id) {
    final t = _find(d, id);
    if (t == null) return;
    t.done = !t.done;
    t.updatedAt = _now();
    _changed();
  }

  void rename(DateTime d, String id, String title) {
    final t = _find(d, id);
    title = title.trim();
    if (t == null || title.isEmpty) return;
    t.title = title;
    t.updatedAt = _now();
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
    _deleted[t.id] = _now();
    _changed();
    return (t, i);
  }

  void restore(DateTime d, Task t, int index) {
    final list = _days[dayKey(d)] ??= [];
    list.insert(index.clamp(0, list.length), t);
    _deleted.remove(t.id);
    t.updatedAt = _now();
    _renumberIfNeeded(list, list.indexOf(t));
    _changed();
  }

  /// [newIndex] is the final position after removal (as given by onReorderItem).
  void reorder(DateTime d, int oldIndex, int newIndex) {
    final list = _days[dayKey(d)];
    if (list == null) return;
    final t = list.removeAt(oldIndex);
    final i = newIndex.clamp(0, list.length);
    list.insert(i, t);
    t.updatedAt = _now();
    _renumberIfNeeded(list, i);
    _changed();
  }

  /// Gives list[i] a position between its neighbours (renumbering the day if there's no room).
  void _renumberIfNeeded(List<Task> list, int i) {
    final before = i > 0 ? list[i - 1].pos : null;
    final after = i < list.length - 1 ? list[i + 1].pos : null;
    double p;
    if (before == null && after == null) {
      p = 0;
    } else if (before == null) {
      p = after! - 1;
    } else if (after == null) {
      p = before + 1;
    } else {
      p = (before + after) / 2;
    }
    if ((before != null && p <= before) || (after != null && p >= after)) {
      final now = _now();
      for (var n = 0; n < list.length; n++) {
        list[n].pos = n.toDouble();
        list[n].updatedAt = now;
      }
      return;
    }
    list[i].pos = p;
  }

  /// Copy unfinished tasks from the previous day that had tasks.
  /// The copies get ids made from the original, so two synced devices carrying over the
  /// same day end up with the same tasks rather than duplicates.
  int carryOverUnfinished(DateTime d) {
    for (var p = addDays(d, -1); !p.isBefore(addDays(d, -14)); p = addDays(p, -1)) {
      final prev = _days[dayKey(p)];
      if (prev == null || prev.isEmpty) continue;
      final todo = prev.where((t) => !t.done).toList();
      final list = _days[dayKey(d)] ??= [];
      final existing = list.map((t) => t.title).toSet();
      var n = 0;
      for (final t in todo) {
        if (existing.contains(t.title)) continue;
        final id = 'carry_${dayKey(d)}_${t.id}';
        if (_deleted.containsKey(id)) _deleted.remove(id);
        list.add(Task(id: id, title: t.title, pos: _nextPos(list)));
        n++;
      }
      if (list.isEmpty) _days.remove(dayKey(d));
      if (n > 0) _changed();
      return n;
    }
    return 0;
  }

  void updateSettings(void Function(Settings s) f) {
    final before = jsonEncode(_syncedSettings(settings));
    f(settings);
    if (settings.end.isBefore(settings.start)) settings.end = settings.start;
    if (jsonEncode(_syncedSettings(settings)) != before) settingsAt = _now();
    _changed();
  }

  /// Deletes every task (on every synced device) and resets the settings.
  void resetAll(DateTime today) {
    final now = _now();
    for (final list in _days.values) {
      for (final t in list) {
        _deleted[t.id] = now;
      }
    }
    _days.clear();
    for (final id in _notes.keys) {
      _deleted[id] = now;
    }
    _notes.clear();
    final onboarded = settings.onboarded;
    final widgetKey = settings.widgetKey; // the iPhone widget keeps working, just empty
    settings = Settings.initial(today)
      ..onboarded = onboarded
      ..widgetKey = widgetKey;
    settingsAt = now;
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

  void _changed({bool local = true}) {
    revision++;
    if (local) localEdits.value++;
    notifyListeners();
    _saveTimer?.cancel();
    _saveTimer = Timer(const Duration(milliseconds: 300), save);
  }

  // ---- Sync ----

  /// Settings shared between devices. Onboarding and "which devices" stay per device.
  static Map<String, dynamic> _syncedSettings(Settings s) => {
    'start': dayKey(s.start),
    'end': dayKey(s.end),
    'palette': s.paletteId,
    'layout': s.layout.name,
    'widget': s.widgetKey,
    'widgetNotes': s.widgetNotes,
    'custom': s.customColor,
  };

  /// Everything another device needs, in the same shape [merge] reads.
  Map<String, dynamic> toSyncJson() {
    _forgetOldDeletions();
    return {
      'schema': schema,
      'settings': _syncedSettings(settings),
      'settingsAt': settingsAt,
      'days': {for (final e in _days.entries) e.key: e.value.map((t) => t.toJson()).toList()},
      'notes': [for (final n in _notes.values) n.toJson()],
      'deleted': Map.of(_deleted),
    };
  }

  void _forgetOldDeletions() {
    final cutoff = _now() - _forgetDeletedAfter.inMilliseconds;
    _deleted.removeWhere((_, at) => at < cutoff);
  }

  /// Folds another device's data into this one. For each task the later change wins; a task
  /// deleted after its last change stays deleted. Returns true if anything here changed.
  bool merge(Map<String, dynamic> remote) {
    var changed = false;

    final remoteDeleted = _deletedFromJson(remote['deleted']);
    remoteDeleted.forEach((id, at) {
      if ((_deleted[id] ?? -1) < at) {
        _deleted[id] = at;
        changed = true;
      }
    });

    final remoteDays = _daysFromJson(remote['days']);
    final keys = {..._days.keys, ...remoteDays.keys};
    for (final k in keys) {
      final mine = {for (final t in _days[k] ?? const <Task>[]) t.id: t};
      final theirs = {for (final t in remoteDays[k] ?? const <Task>[]) t.id: t};
      final out = <String, Task>{};
      for (final id in {...mine.keys, ...theirs.keys}) {
        final a = mine[id], b = theirs[id];
        final Task winner;
        if (a == null) {
          winner = b!;
        } else if (b == null) {
          winner = a;
        } else {
          winner = b.updatedAt > a.updatedAt ? b : a;
        }
        final deletedAt = _deleted[id];
        if (deletedAt != null && deletedAt >= winner.updatedAt) continue;
        out[id] = winner;
      }
      final list = out.values.toList()
        ..sort((x, y) {
          final c = x.pos.compareTo(y.pos);
          return c != 0 ? c : x.id.compareTo(y.id);
        });
      final before = (_days[k] ?? const <Task>[]).map((t) => jsonEncode(t.toJson())).join();
      final after = list.map((t) => jsonEncode(t.toJson())).join();
      if (before != after) {
        changed = true;
        if (list.isEmpty) {
          _days.remove(k);
        } else {
          _days[k] = list.map((t) => t.copy()).toList();
        }
      }
    }

    final remoteNotes = _notesFromJson(remote['notes']);
    for (final id in {..._notes.keys, ...remoteNotes.keys}) {
      final a = _notes[id], b = remoteNotes[id];
      final winner = a == null ? b! : (b != null && b.updatedAt > a.updatedAt ? b : a);
      final deletedAt = _deleted[id];
      if (deletedAt != null && deletedAt >= winner.updatedAt) {
        if (_notes.remove(id) != null) changed = true;
        continue;
      }
      if (!identical(winner, a)) {
        _notes[id] = winner.copy();
        changed = true;
      }
    }

    final rs = remote['settings'] as Map<String, dynamic>?;
    final rAt = (remote['settingsAt'] as num?)?.toInt() ?? 0;
    if (rs != null && rAt > settingsAt) {
      final keep = settings;
      final merged = Settings.fromJson({...keep.toJson(), ...rs});
      settings = merged
        ..onboarded = keep.onboarded
        ..devices = keep.devices;
      settingsAt = rAt;
      changed = true;
    }

    if (changed) _changed(local: false);
    return changed;
  }

  Future<void> save() async {
    final prefs = _prefs;
    if (prefs == null) return;
    await prefs.setString(
      _key,
      jsonEncode({
        'schema': schema,
        'settings': settings.toJson(),
        'settingsAt': settingsAt,
        'days': {for (final e in _days.entries) e.key: e.value.map((t) => t.toJson()).toList()},
        'notes': [for (final n in _notes.values) n.toJson()],
        'deleted': _deleted,
      }),
    );
  }
}
