// Renders the main screens with sample data to screenshots/*.png.
// Run: flutter test test/screenshots_test.dart --update-goldens
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:heatmap_app/src/app.dart';
import 'package:heatmap_app/src/data/store.dart';
import 'package:heatmap_app/src/models.dart';

Future<void> _loadFont(String family, String path) async {
  final f = File(path);
  if (!f.existsSync()) return;
  final loader = FontLoader(family)..addFont(Future.value(ByteData.sublistView(f.readAsBytesSync())));
  await loader.load();
}

AppStore _sample(DateTime today, [String palette = 'arctic']) {
  final s = Settings(start: DateTime(2026, 12, 1), end: DateTime(2027, 6, 30), onboarded: true, paletteId: palette);
  final store = AppStore.memory(s);
  final pattern = [3, 2, 3, 0, 1, 3, 3, 2, 1, 3, 3, 0, 2, 3, 3, 1, 2, 3, 3, 3];
  var i = 0;
  for (var d = s.start; d.isBefore(today); d = addDays(d, 1), i++) {
    final done = pattern[i % pattern.length];
    for (var k = 0; k < 3; k++) {
      store.addTask(d, 'Task $k');
      if (k < done) store.toggle(d, store.tasksFor(d).last.id);
    }
  }
  for (final t in ['Solve 3 DSA problems', 'Gym, 45 minutes', 'Read 20 pages', 'Apply to 2 internships']) {
    store.addTask(today, t);
  }
  store.toggle(today, store.tasksFor(today)[0].id);
  store.toggle(today, store.tasksFor(today)[2].id);
  store.saveNote(text: 'Book ideas\nAtomic Habits, Deep Work', color: 2);
  store.saveNote(heading: 'Groceries', text: '☑ Milk\n☐ Eggs\n☐ Bread\n☑ Coffee');
  store.saveNote(
    heading: 'Internship prep',
    text: 'Two applications a day until January.\n\n☑ Update resume\n☐ Practise system design, one full question with a timer\n☐ Ask Ravi for a referral',
    remindAt: DateTime(today.year, today.month, today.day + 2, 18),
    pinned: true,
    color: 1,
  );
  return store;
}

void main() {
  final flutterRoot = Platform.environment['FLUTTER_ROOT'] ?? r'C:\Users\Mallesh\dev\flutter';

  setUpAll(() async {
    await _loadFont('Roboto', r'C:\Windows\Fonts\segoeui.ttf');
    await _loadFont('Roboto', r'C:\Windows\Fonts\segoeuib.ttf');
    await _loadFont('Georgia', r'C:\Windows\Fonts\georgia.ttf');
    await _loadFont('MaterialIcons', '$flutterRoot/bin/cache/artifacts/material_fonts/MaterialIcons-Regular.otf');
  });

  for (final (name, size) in [('phone', Size(412, 915)), ('desktop', Size(1280, 800))]) {
    for (final (tab, label) in [(0, 'today'), (1, 'notes'), (2, 'heatmap'), (3, 'settings')]) {
      testWidgets('$name $label', (tester) async {
        tester.view.physicalSize = size * 2;
        tester.view.devicePixelRatio = 2;
        addTearDown(tester.view.reset);
        final today = dateOnly(DateTime.now());
        await tester.pumpWidget(HeatmapApp(store: _sample(today)));
        await tester.pumpAndSettle();
        if (tab > 0) {
          await tester.tap(find.text(['Today', 'Notes', 'Heatmap', 'Settings'][tab]).last);
          await tester.pumpAndSettle();
        }
        await expectLater(find.byType(MaterialApp), matchesGoldenFile('../screenshots/${name}_$label.png'));
        await tester.pumpWidget(const SizedBox()); // dispose the app so its midnight timer is cancelled
        await tester.pump(const Duration(seconds: 1)); // let the store's save debounce fire
      });
    }
  }

  // Every palette, light and dark: Today, Notes and the note editor.
  for (final palette in ['arctic', 'green', 'violet', 'sunset', 'mono', 'custom']) {
    for (final b in Brightness.values) {
      testWidgets('$palette ${b.name}', (tester) async {
        tester.view.physicalSize = const Size(412, 915) * 2;
        tester.view.devicePixelRatio = 2;
        tester.platformDispatcher.platformBrightnessTestValue = b;
        addTearDown(tester.view.reset);
        addTearDown(tester.platformDispatcher.clearAllTestValues);
        Future<void> shot(String n) =>
            expectLater(find.byType(MaterialApp), matchesGoldenFile('../screenshots/themes/${palette}_${b.name}_$n.png'));
        await tester.pumpWidget(HeatmapApp(store: _sample(dateOnly(DateTime.now()), palette)));
        await tester.pumpAndSettle();
        await shot('1today');
        await tester.tap(find.text('Notes').last);
        await tester.pumpAndSettle();
        await shot('2notes');
        await tester.tap(find.text('Internship prep'));
        await tester.pumpAndSettle();
        await shot('3editor');
        await tester.pumpWidget(const SizedBox());
        await tester.pump(const Duration(seconds: 1));
      });
    }
  }
}
