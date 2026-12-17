import 'package:flutter/painting.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:heatmap_app/src/data/store.dart';
import 'package:heatmap_app/src/heatmap/logic.dart';
import 'package:heatmap_app/src/heatmap/palette.dart';
import 'package:heatmap_app/src/models.dart';
import 'package:heatmap_app/src/platform/wallpaper_bridge.dart';

void main() {
  test('level thresholds', () {
    expect(level((done: 0, total: 0)), 0);
    expect(level((done: 0, total: 3)), 0);
    expect(level((done: 1, total: 4)), 1); // 25%
    expect(level((done: 1, total: 3)), 2); // 33%
    expect(level((done: 2, total: 3)), 3); // 67%
    expect(level((done: 4, total: 5)), 3); // 80%
    expect(level((done: 5, total: 6)), 4); // 83%
    expect(level((done: 3, total: 3)), 4);
  });

  test('day colours: future, missed, done, outside range', () {
    final s = Settings(start: DateTime(2026, 12, 1), end: DateTime(2026, 12, 31));
    final pal = paletteById('arctic');
    final store = AppStore.memory(s);
    store.addTask(DateTime(2026, 12, 2), 'a');
    store.toggle(DateTime(2026, 12, 2), store.tasksFor(DateTime(2026, 12, 2)).first.id);
    final today = DateTime(2026, 12, 5);
    expect(dayColor(DateTime(2026, 11, 30), today, s, pal, store.progressOf), pal.filler);
    expect(dayColor(DateTime(2026, 12, 1), today, s, pal, store.progressOf), pal.missed);
    expect(dayColor(DateTime(2026, 12, 2), today, s, pal, store.progressOf), pal.shades[3]);
    expect(dayColor(DateTime(2026, 12, 6), today, s, pal, store.progressOf), pal.future);
  });

  test('custom colour builds a dark-to-light palette that syncs', () {
    final s = Settings(start: DateTime(2026, 12, 1), end: DateTime(2026, 12, 31), paletteId: 'custom', customColor: 0xFF26A641);
    final light = s.palette.shades.map((c) => HSLColor.fromColor(c).lightness).toList();
    expect(light, orderedEquals([...light]..sort()));
    expect(s.palette.missed, const Color(0xFF000000));
    expect(Settings.fromJson(s.toJson()).customColor, 0xFF26A641);
    expect(paletteById('green').missed, const Color(0xFF000000)); // GitHub-style empty day
  });

  test('streaks ignore an unfinished today', () {
    final s = Settings(start: DateTime(2026, 12, 1), end: DateTime(2026, 12, 31));
    final store = AppStore.memory(s);
    void doneOn(int day) {
      final d = DateTime(2026, 12, day);
      store.addTask(d, 'x');
      store.toggle(d, store.tasksFor(d).first.id);
    }

    for (final d in [1, 2, 4, 5, 6]) {
      doneOn(d);
    }
    store.addTask(DateTime(2026, 12, 7), 'not yet'); // today, unfinished
    final st = computeStats(s, DateTime(2026, 12, 7), store.progressOf);
    expect(st.currentStreak, 3);
    expect(st.bestStreak, 3);
    expect(st.productiveDays, 5);
    expect(st.dayNumber, 7);
    expect(st.daysLeft, 24);
  });

  test('task ids stay unique when added in a burst', () {
    final store = AppStore.memory(Settings(start: DateTime(2026, 12, 1), end: DateTime(2026, 12, 31)));
    final d = DateTime(2026, 12, 1);
    for (var i = 0; i < 200; i++) {
      store.addTask(d, 't$i');
    }
    expect(store.tasksFor(d).map((t) => t.id).toSet().length, 200);
  });

  test('wallpaper snapshot has range, colours and levels', () {
    final s = Settings(start: DateTime(2026, 12, 1), end: DateTime(2026, 12, 31), layout: HeatmapLayout.grid);
    final store = AppStore.memory(s);
    final d = DateTime(2026, 12, 3);
    store.addTask(d, 'a');
    store.addTask(d, 'b');
    store.toggle(d, store.tasksFor(d).first.id);
    final j = WallpaperBridge.snapshot(store, now: DateTime(2026, 12, 3, 15));
    expect(j['start'], '2026-12-01');
    expect(j['end'], '2026-12-31');
    expect(j['layout'], 'grid');
    expect(j['levels'], {'2026-12-03': 2});
    expect((j['colors'] as Map)['bg'], 0xFF334155);
    expect(((j['colors'] as Map)['shades'] as List).length, 4);
    expect(j['today'], {'date': '2026-12-03', 'done': 1, 'total': 2});
  });

  test('carry over unfinished tasks', () {
    final s = Settings(start: DateTime(2026, 12, 1), end: DateTime(2026, 12, 31));
    final store = AppStore.memory(s);
    final y = DateTime(2026, 12, 3), t = DateTime(2026, 12, 4);
    store.addTask(y, 'done one');
    store.addTask(y, 'left over');
    store.toggle(y, store.tasksFor(y).first.id);
    expect(store.carryOverUnfinished(t), 1);
    expect(store.tasksFor(t).single.title, 'left over');
    expect(store.tasksFor(t).single.done, false);
  });
}
