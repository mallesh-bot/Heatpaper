import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:heatmap_app/src/heatmap/palette.dart';
import 'package:heatmap_app/src/ui/checklist.dart';
import 'package:heatmap_app/src/ui/notebook.dart';

/// "|" marks the cursor.
TextEditingValue at(String t) =>
    TextEditingValue(text: t.replaceFirst('|', ''), selection: TextSelection.collapsed(offset: t.indexOf('|')));

String edit(String before, String after) {
  final v = ChecklistFormatter().formatEditUpdate(at(before), at(after));
  return v.text.replaceRange(v.selection.start, v.selection.start, '|');
}

void main() {
  test('enter continues a list and ends it on an empty item', () {
    expect(edit('☐ milk|', '☐ milk\n|'), '☐ milk\n☐ |');
    expect(edit('☑ mi|lk', '☑ mi\n|lk'), '☑ mi\n☐ |lk');
    expect(edit('☐ milk\n☐ |', '☐ milk\n☐ \n|'), '☐ milk\n|');
    expect(edit('plain|', 'plain\n|'), 'plain\n|');
    expect(edit('|', '\n|'), '\n|');
  });

  test('backspace at the start of an item removes its box only', () {
    expect(edit('a\n☐ |milk', 'a\n☐|milk'), 'a\n|milk');
    expect(edit('☐ m|ilk', '☐ |ilk'), '☐ |ilk');
  });

  test('list button, ticking, and the cursor stays off the hidden marker', () {
    final c = ChecklistController(text: 'milk\neggs')..selection = const TextSelection(baseOffset: 0, extentOffset: 9);
    c.toggleList();
    expect(c.text, '☐ milk\n☐ eggs');
    c.toggleAt(7);
    expect(c.text, '☐ milk\n☑ eggs');
    c.selection = const TextSelection.collapsed(offset: 7);
    expect(c.selection.start, 9); // pushed past the marker
    c.selection = const TextSelection.collapsed(offset: 8); // left arrow
    expect(c.selection.start, 6); // end of the line above
    c.selection = const TextSelection(baseOffset: 0, extentOffset: 13);
    c.toggleList();
    expect(c.text, 'milk\neggs');
  });

  testWidgets('tapping a box in the margin ticks that line', (tester) async {
    final c = ChecklistController(text: 'Shop\n☐ milk\n☐ eggs');
    var changes = 0;
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(body: RuledTextField(controller: c, gutter: gutter, textStart: textStart, onChanged: () => changes++)),
    ));
    await tester.tapAt(const Offset(gutter / 2, 32 * 2.5));
    await tester.pump();
    expect(c.text, 'Shop\n☐ milk\n☑ eggs');
    await tester.tapAt(const Offset(gutter / 2, 16)); // a plain line has no box
    expect(changes, 1);
  });

  test('every theme stays readable, light and dark', () {
    final all = [
      ...palettes,
      for (final c in [...Colors.primaries, Colors.white, Colors.black]) customPalette(c),
    ];
    for (final p in all) {
      expect(contrast(blockColor(p), Colors.white), greaterThanOrEqualTo(4.5), reason: '${p.name} block');
      for (final b in Brightness.values) {
        final s = notebookTheme(p, b).colorScheme;
        for (final (name, fg, bg) in [
          ('ink', s.onSurface, s.surface),
          ('faded', s.onSurfaceVariant, s.surface),
          ('pen', s.primary, s.surface),
          ('button', s.onPrimary, s.primary),
          ('tint', s.onPrimaryContainer, s.primaryContainer),
        ]) {
          expect(contrast(fg, bg), greaterThanOrEqualTo(4.5), reason: '${p.name} ${p.accent} ${b.name} $name');
        }
      }
    }
  });
}
