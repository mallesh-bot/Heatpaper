import 'dart:convert';

import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:heatmap_app/src/data/store.dart';
import 'package:heatmap_app/src/models.dart';
import 'package:heatmap_app/src/platform/widget_uploader.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  AppStore newStore() => AppStore.memory(Settings(start: DateTime(2026, 12, 1), end: DateTime(2027, 5, 29)));

  test('off until turned on; then uploads the summary once per change', () async {
    final calls = <http.Request>[];
    final client = MockClient((r) async {
      calls.add(r);
      return http.Response('{"ok":true}', 200);
    });
    final store = newStore();
    final up = WidgetUploader(store, client: client, delay: Duration.zero);
    expect(await up.upload(), false);
    expect(calls, isEmpty);

    up.turnOn();
    final key = store.settings.widgetKey!;
    expect(key, matches(RegExp(r'^[0-9a-f]{32}$')));
    await Future<void>.delayed(const Duration(milliseconds: 10));
    expect(calls.length, 1);
    expect(calls.single.method, 'PUT');
    expect(calls.single.url.toString(), 'https://heatpaper.pages.dev/api/widget/$key');
    final body = jsonDecode(calls.single.body) as Map<String, dynamic>;
    expect(body['start'], '2026-12-01');
    expect(body.containsKey('levels'), true);

    // nothing changed: no second upload
    await up.upload();
    expect(calls.length, 1);

    // a task changes the level: uploads again, and task names never leave the device
    final d = dateOnly(DateTime.now());
    store.addTask(d, 'secret task name');
    store.toggle(d, store.tasksFor(d).single.id);
    await Future<void>.delayed(const Duration(milliseconds: 10));
    expect(calls.length, 2);
    expect(calls.last.body.contains('secret'), false);

    await up.turnOff();
    expect(store.settings.widgetKey, isNull);
    expect(calls.last.method, 'DELETE');
    up.dispose();
  });

  test('the key syncs with the other settings', () {
    final s = Settings(start: DateTime(2026, 12, 1), end: DateTime(2027, 5, 29), widgetKey: 'abc');
    expect(Settings.fromJson(s.toJson()).widgetKey, 'abc');
    final a = newStore()..updateSettings((s) => s.widgetKey = 'k1');
    final b = newStore();
    expect(b.merge(a.toSyncJson()), true);
    expect(b.settings.widgetKey, 'k1');
  });

  test('a failed upload is retried later', () async {
    var fail = true;
    final client = MockClient((r) async => fail ? http.Response('down', 503) : http.Response('{"ok":true}', 200));
    final store = newStore()..updateSettings((s) => s.widgetKey = WidgetUploader.newKey());
    final up = WidgetUploader(store, client: client, delay: const Duration(hours: 1));
    expect(await up.upload(), false);
    fail = false;
    expect(await up.upload(), true);
    up.dispose();
  });

  test('note titles go up only when the notes widget is switched on', () async {
    final bodies = <String>[];
    final client = MockClient((r) async {
      bodies.add(r.body);
      return http.Response('{"ok":true}', 200);
    });
    final store = newStore()..updateSettings((s) => s.widgetKey = WidgetUploader.newKey());
    store.saveNote(text: 'Dentist\nbring card');
    final up = WidgetUploader(store, client: client, delay: const Duration(hours: 1));
    await up.upload();
    expect(bodies.last.contains('Dentist'), false);
    store.updateSettings((s) => s.widgetNotes = true);
    await up.upload();
    final notes = (jsonDecode(bodies.last) as Map)['notes'] as List;
    expect(notes.single['t'], 'Dentist');
    up.dispose();
  });

  test('leaving the app uploads a waiting change straight away', () async {
    var puts = 0;
    final client = MockClient((r) async {
      puts++;
      return http.Response('{"ok":true}', 200);
    });
    final store = newStore()..updateSettings((s) => s.widgetKey = WidgetUploader.newKey());
    final up = WidgetUploader(store, client: client, delay: const Duration(hours: 1));
    store.addTask(DateTime.now(), 'Gym');
    expect(puts, 0); // still waiting out the delay
    final binding = TestWidgetsFlutterBinding.instance;
    binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
    await Future<void>.delayed(const Duration(milliseconds: 10));
    expect(puts, 1);
    binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    up.dispose();
  });
}
