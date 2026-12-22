import 'package:flutter_test/flutter_test.dart';
import 'package:heatmap_app/src/data/store.dart';
import 'package:heatmap_app/src/models.dart';
import 'package:heatmap_app/src/platform/calendar/calendar.dart';

void main() {
  AppStore newStore() => AppStore.memory(Settings(start: DateTime(2026, 12, 1), end: DateTime(2027, 5, 29)));

  test('add, edit, delete and undo notes', () {
    final s = newStore();
    final n = s.saveNote(text: 'Groceries\nmilk, eggs')!;
    expect(n.title, 'Groceries');
    expect(n.body, 'milk, eggs');
    final at = DateTime(2026, 12, 20, 9);
    s.saveNote(id: n.id, text: n.text, remindAt: at);
    expect(s.notes.single.remindAt, at);
    expect(s.saveNote(id: n.id, text: '   '), isNull); // emptied = deleted
    expect(s.notes, isEmpty);
    s.restoreNote(n);
    expect(s.notes.single.id, n.id);
  });

  test('heading is the title; without one the first line is', () {
    final s = newStore();
    final n = s.saveNote(heading: 'Trip', text: 'pack bags\nbook cab')!;
    expect(n.title, 'Trip');
    expect(n.body, 'pack bags\nbook cab');
    expect(Note.fromJson(n.toJson()).title, 'Trip'); // survives sync
    expect(s.saveNote(id: n.id, heading: 'Trip', text: '')!.body, ''); // heading alone keeps the note
    expect(s.saveNote(id: n.id, heading: ' ', text: 'call mum\nat 6')!.title, 'call mum');
  });

  test('pin, colour and tick boxes are kept, synced and sorted', () {
    final s = newStore(), other = newStore();
    final n = s.saveNote(heading: 'List', text: '☑ milk\n☐ eggs\nplain ☐ text', pinned: true, color: 3)!;
    s.saveNote(text: '☐ newer');
    expect(s.notes.map((x) => x.title), ['List', 'newer']); // pinned first, box not part of the title
    expect(n.checks, (done: 1, total: 2));
    other.merge(s.toSyncJson());
    expect(other.noteById(n.id)!.pinned, true);
    expect(other.noteById(n.id)!.color, 3);
  });

  test('notes sync: later edit wins, deletions stick', () async {
    final a = newStore(), b = newStore();
    final n = a.saveNote(text: 'one')!;
    expect(b.merge(a.toSyncJson()), true);
    expect(b.notes.single.text, 'one');
    await Future<void>.delayed(const Duration(milliseconds: 5));
    b.saveNote(id: n.id, text: 'two');
    expect(a.merge(b.toSyncJson()), true);
    expect(a.notes.single.text, 'two');
    a.removeNote(n.id);
    expect(b.merge(a.toSyncJson()), true);
    expect(b.notes, isEmpty);
    expect(a.merge(b.toSyncJson()), false);
  });

  test('calendar file escapes text and alerts at the time', () {
    final ics = icsEvent(id: 'x1', title: 'Call; mum, today', details: 'line1\nline2', at: DateTime.utc(2026, 12, 20, 9), now: DateTime.utc(2026, 12, 1));
    expect(ics, contains('DTSTART:20261220T090000Z'));
    expect(ics, contains('DTEND:20261220T093000Z'));
    expect(ics, contains(r'SUMMARY:Call\; mum\, today'));
    expect(ics, contains(r'DESCRIPTION:line1\nline2'));
    expect(ics, contains('TRIGGER:PT0M'));
    expect(ics.split('\r\n').every((l) => l.length <= 75), true);
    final long = icsEvent(id: 'x', title: 'a' * 200, at: DateTime.utc(2026), now: DateTime.utc(2026));
    expect(long.replaceAll('\r\n ', ''), contains('SUMMARY:${'a' * 200}'));
  });
}
