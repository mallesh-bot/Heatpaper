import 'package:flutter_test/flutter_test.dart';
import 'package:heatmap_app/src/data/store.dart';
import 'package:heatmap_app/src/models.dart';
import 'package:heatmap_app/src/platform/wallpaper_bridge.dart';

void main() {
  test('Android tasks widget gets today\'s tasks in order, with ticks', () {
    final store = AppStore.memory(Settings(start: DateTime(2026, 12, 1), end: DateTime(2027, 5, 29)));
    final day = DateTime(2026, 12, 19);
    store.addTask(day, 'Gym');
    store.addTask(day, 'Read');
    store.addTask(day.add(const Duration(days: 1)), 'Tomorrow');
    store.toggle(day, store.tasksFor(day).first.id);
    expect(WallpaperBridge.tasksSnapshot(store, now: day), {
      'date': '2026-12-19',
      'tasks': [
        {'t': 'Gym', 'd': true},
        {'t': 'Read', 'd': false},
      ],
    });
  });
}
