import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:heatmap_app/src/data/store.dart';
import 'package:heatmap_app/src/models.dart';

/// Two devices ("laptop" and "phone") exchanging data the way Google sync does.
void main() {
  final day = DateTime(2026, 12, 7);
  Settings s() => Settings(start: DateTime(2026, 12, 1), end: DateTime(2026, 12, 31), onboarded: true);
  Map<String, dynamic> wire(AppStore a) => jsonDecode(jsonEncode(a.toSyncJson())) as Map<String, dynamic>;
  List<String> titles(AppStore a, [DateTime? d]) => a.tasksFor(d ?? day).map((t) => t.title).toList();
  void sync(AppStore a, AppStore b) {
    a.merge(wire(b));
    b.merge(wire(a));
  }

  Future<void> tick() => Future.delayed(const Duration(milliseconds: 3));

  test('tasks added on each device end up on both, in order', () async {
    final laptop = AppStore.memory(s()), phone = AppStore.memory(s());
    laptop.addTask(day, 'Gym');
    await tick();
    phone.addTask(day, 'Read');
    sync(laptop, phone);
    expect(titles(laptop), titles(phone));
    expect(titles(laptop).toSet(), {'Gym', 'Read'});
  });

  test('the later change to the same task wins', () async {
    final laptop = AppStore.memory(s()), phone = AppStore.memory(s());
    laptop.addTask(day, 'Gym');
    sync(laptop, phone);
    final id = laptop.tasksFor(day).first.id;
    laptop.rename(day, id, 'Gym 30 min');
    await tick();
    phone.toggle(day, id); // later: phone's version (old title, done) wins
    sync(laptop, phone);
    expect(laptop.tasksFor(day).single.done, isTrue);
    expect(phone.tasksFor(day).single.done, isTrue);
    expect(titles(laptop), titles(phone));
  });

  test('a deleted task stays deleted, but Undo brings it back everywhere', () async {
    final laptop = AppStore.memory(s()), phone = AppStore.memory(s());
    laptop.addTask(day, 'Gym');
    laptop.addTask(day, 'Read');
    sync(laptop, phone);
    await tick();
    final removed = phone.remove(day, phone.tasksFor(day).first.id)!;
    sync(laptop, phone);
    expect(titles(laptop), ['Read']);
    sync(laptop, phone); // stale copies must not resurrect it
    expect(titles(laptop), ['Read']);
    await tick();
    phone.restore(day, removed.$1, removed.$2);
    sync(laptop, phone);
    expect(titles(laptop), ['Gym', 'Read']);
    expect(titles(phone), ['Gym', 'Read']);
  });

  test('reordering syncs', () async {
    final laptop = AppStore.memory(s()), phone = AppStore.memory(s());
    for (final t in ['a', 'b', 'c']) {
      laptop.addTask(day, t);
    }
    sync(laptop, phone);
    await tick();
    phone.reorder(day, 2, 0); // c to the top
    sync(laptop, phone);
    expect(titles(laptop), ['c', 'a', 'b']);
  });

  test('carrying over the same day on both devices does not duplicate', () async {
    final laptop = AppStore.memory(s()), phone = AppStore.memory(s());
    final yesterday = DateTime(2026, 12, 6);
    laptop.addTask(yesterday, 'Unfinished');
    sync(laptop, phone);
    laptop.carryOverUnfinished(day);
    phone.carryOverUnfinished(day);
    sync(laptop, phone);
    expect(titles(laptop), ['Unfinished']);
    expect(titles(phone), ['Unfinished']);
  });

  test('settings follow the later change; onboarding stays per device', () async {
    final laptop = AppStore.memory(s()), phone = AppStore.memory(s()..onboarded = false);
    laptop.updateSettings((x) => x.paletteId = 'ember');
    sync(laptop, phone);
    expect(phone.settings.paletteId, 'ember');
    expect(phone.settings.onboarded, isFalse);
    await tick();
    phone.updateSettings((x) => x.layout = HeatmapLayout.grid);
    sync(laptop, phone);
    expect(laptop.settings.layout, HeatmapLayout.grid);
    expect(laptop.settings.paletteId, 'ember');
  });

  test('merging changes nothing when both sides already match', () {
    final laptop = AppStore.memory(s()), phone = AppStore.memory(s());
    laptop.addTask(day, 'Gym');
    sync(laptop, phone);
    expect(laptop.merge(wire(phone)), isFalse);
    expect(phone.merge(wire(laptop)), isFalse);
  });

  test('merging another device does not count as a local edit', () {
    final laptop = AppStore.memory(s()), phone = AppStore.memory(s());
    phone.addTask(day, 'Gym');
    final before = laptop.localEdits.value;
    laptop.merge(wire(phone));
    expect(laptop.localEdits.value, before);
    expect(titles(laptop), ['Gym']);
  });

  test('delete-all on one device clears the other', () async {
    final laptop = AppStore.memory(s()), phone = AppStore.memory(s());
    laptop.addTask(day, 'Gym');
    sync(laptop, phone);
    await tick();
    phone.resetAll(day);
    sync(laptop, phone);
    expect(titles(laptop), isEmpty);
  });
}
