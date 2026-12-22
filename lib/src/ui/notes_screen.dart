import 'package:flutter/material.dart';

import '../data/store.dart';
import '../models.dart';
import '../platform/calendar/calendar.dart';
import 'checklist.dart';
import 'format.dart';
import 'notebook.dart';

/// The notebook's index page: every note on its own line, pinned ones first.
class NotesScreen extends StatefulWidget {
  const NotesScreen({super.key, required this.store});

  final AppStore store;

  @override
  State<NotesScreen> createState() => _NotesScreenState();
}

class _NotesScreenState extends State<NotesScreen> {
  final _query = TextEditingController();

  AppStore get store => widget.store;

  @override
  void dispose() {
    _query.dispose();
    super.dispose();
  }

  void _open(BuildContext context, [Note? note]) {
    Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => NoteEditor(store: store, noteId: note?.id)));
  }

  void _delete(BuildContext context, Note n) {
    final removed = store.removeNote(n.id);
    if (removed == null) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(
        content: Text('Deleted "${n.title}"'),
        action: SnackBarAction(label: 'Undo', onPressed: () => store.restoreNote(removed)),
      ));
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final muted = TextStyle(color: scheme.onSurfaceVariant, height: 1.5);
    return ListenableBuilder(
      listenable: Listenable.merge([store, _query]),
      builder: (context, _) {
        final all = store.notes;
        final q = _query.text.trim().toLowerCase();
        final notes = q.isEmpty ? all : all.where((n) => '${n.heading}\n${n.text}'.toLowerCase().contains(q)).toList();
        return Scaffold(
          backgroundColor: Colors.transparent,
          floatingActionButton: FloatingActionButton.extended(
            onPressed: () => _open(context),
            icon: const Icon(Icons.edit_outlined),
            label: const Text('New note'),
          ),
          body: NotebookPage(
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              PageTitle('Notes', subtitle: all.isEmpty ? null : '${all.length} note${all.length == 1 ? '' : 's'}'),
              if (all.isNotEmpty)
                Container(
                  height: rowHeight,
                  decoration: BoxDecoration(border: Border.symmetric(horizontal: BorderSide(color: scheme.outlineVariant))),
                  child: Row(children: [
                    SizedBox(width: gutter, child: Icon(Icons.search, size: 20, color: scheme.onSurfaceVariant)),
                    const SizedBox(width: textStart - gutter),
                    Expanded(
                      child: TextField(
                        controller: _query,
                        textInputAction: TextInputAction.search,
                        decoration: InputDecoration(hintText: 'Search notes', hintStyle: muted, border: InputBorder.none),
                      ),
                    ),
                    if (q.isNotEmpty) IconButton(tooltip: 'Clear search', icon: const Icon(Icons.close, size: 20), onPressed: _query.clear),
                    const SizedBox(width: 4),
                  ]),
                ),
              Expanded(
                child: notes.isEmpty
                    ? SingleChildScrollView(
                        padding: const EdgeInsets.fromLTRB(textStart, 28, 24, 24),
                        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                          Text(all.isEmpty ? 'A blank page' : 'No matches', style: Theme.of(context).textTheme.headlineSmall),
                          const SizedBox(height: 8),
                          Text(
                            all.isEmpty
                                ? 'Write down ideas, shopping lists or anything to remember. Add tick boxes, a colour or a reminder.'
                                : 'No note mentions "${_query.text.trim()}".',
                            style: muted,
                          ),
                        ]),
                      )
                    : ListView.builder(
                        padding: const EdgeInsets.only(bottom: 96),
                        itemCount: notes.length,
                        itemBuilder: (context, i) {
                          final n = notes[i];
                          return _NoteTile(
                            key: ValueKey(n.id),
                            note: n,
                            color: n.color == 0 ? null : noteColor(store.settings.palette, n.color),
                            onTap: () => _open(context, n),
                            onDelete: () => _delete(context, n),
                          );
                        },
                      ),
              ),
            ]),
          ),
        );
      },
    );
  }
}

String reminderLabel(BuildContext context, DateTime at) {
  final today = dateOnly(DateTime.now());
  final time = TimeOfDay.fromDateTime(at).format(context);
  return '${relativeDay(dateOnly(at), today)}, $time';
}

/// A coloured page tab stuck to the edge of the paper.
class _PageTab extends StatelessWidget {
  const _PageTab(this.color);

  final Color color;

  @override
  Widget build(BuildContext context) => DecoratedBox(
        decoration: BoxDecoration(color: color, borderRadius: const BorderRadius.horizontal(right: Radius.circular(4))),
      );
}

class _NoteTile extends StatelessWidget {
  const _NoteTile({super.key, required this.note, required this.color, required this.onTap, required this.onDelete});

  final Note note;
  final Color? color;
  final VoidCallback onTap, onDelete;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context);
    final scheme = t.colorScheme;
    final remind = note.remindAt;
    final past = remind != null && remind.isBefore(DateTime.now());
    final checks = note.checks;
    final preview = note.body.split('\n').map((l) => l.replaceFirst(checkItem, '')).where((l) => l.trim().isNotEmpty).join(' · ');
    Widget meta(IconData icon, String label, Color c) => Row(mainAxisSize: MainAxisSize.min, children: [
          Icon(icon, size: 16, color: c),
          const SizedBox(width: 5),
          Text(label, style: TextStyle(fontSize: 13, color: c)),
        ]);
    return Dismissible(
      key: ValueKey('dismiss_${note.id}'),
      direction: DismissDirection.endToStart,
      onDismissed: (_) => onDelete(),
      background: Container(
        alignment: Alignment.centerRight,
        padding: const EdgeInsets.only(right: 20),
        color: scheme.errorContainer,
        child: Icon(Icons.delete_outline, color: scheme.onErrorContainer),
      ),
      child: Stack(children: [
        RuledRow(
          onTap: onTap,
          margin: note.pinned ? Icon(Icons.push_pin, size: 18, color: scheme.primary, semanticLabel: 'Pinned') : null,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(0, 14, 20, 14),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(note.title, maxLines: 1, overflow: TextOverflow.ellipsis, style: t.textTheme.titleLarge),
              if (preview.isNotEmpty) ...[
                const SizedBox(height: 4),
                Text(preview,
                    maxLines: 2, overflow: TextOverflow.ellipsis, style: TextStyle(color: scheme.onSurfaceVariant, height: 1.45)),
              ],
              if (remind != null || checks.total > 0) ...[
                const SizedBox(height: 8),
                Wrap(spacing: 16, runSpacing: 4, children: [
                  if (checks.total > 0) meta(Icons.check_box_outlined, '${checks.done} of ${checks.total}', scheme.onSurfaceVariant),
                  if (remind != null)
                    meta(past ? Icons.notifications_none : Icons.notifications_active_outlined, reminderLabel(context, remind),
                        past ? scheme.onSurfaceVariant : scheme.primary),
                ]),
              ],
            ]),
          ),
        ),
        if (color != null) Positioned(left: 0, top: 12, bottom: 13, width: 8, child: _PageTab(color!)),
      ]),
    );
  }
}

/// Writing or editing one note. Saves on every keystroke; an emptied note is deleted.
class NoteEditor extends StatefulWidget {
  const NoteEditor({super.key, required this.store, this.noteId});

  final AppStore store;
  final String? noteId;

  @override
  State<NoteEditor> createState() => _NoteEditorState();
}

class _NoteEditorState extends State<NoteEditor> {
  late String? id = widget.noteId;
  late final _heading = TextEditingController(text: widget.store.noteById(id ?? '')?.heading ?? '');
  late final _text = ChecklistController(text: widget.store.noteById(id ?? '')?.text ?? '');
  late DateTime? remindAt = widget.store.noteById(id ?? '')?.remindAt;
  late bool pinned = widget.store.noteById(id ?? '')?.pinned ?? false;
  late int color = widget.store.noteById(id ?? '')?.color ?? 0;

  void _save() {
    final saved = widget.store.saveNote(id: id, heading: _heading.text, text: _text.text, remindAt: remindAt, pinned: pinned, color: color);
    id = saved?.id;
  }

  void _onEdit() {
    final wasNew = id == null;
    _save();
    if (wasNew && id != null) setState(() {});
  }

  @override
  void dispose() {
    _heading.dispose();
    _text.dispose(); // every keystroke already saved
    super.dispose();
  }

  Future<void> _pickReminder() async {
    final now = DateTime.now();
    final start = remindAt ?? DateTime(now.year, now.month, now.day, now.hour + 1);
    final day = await showDatePicker(
      context: context,
      initialDate: start.isBefore(now) ? now : start,
      firstDate: dateOnly(now),
      lastDate: DateTime(now.year + 5),
      helpText: 'Remind me on',
    );
    if (day == null || !mounted) return;
    final time = await showTimePicker(context: context, initialTime: TimeOfDay.fromDateTime(start), helpText: 'Remind me at');
    if (time == null || !mounted) return;
    setState(() => remindAt = DateTime(day.year, day.month, day.day, time.hour, time.minute));
    _save();
    if (id == null) return; // nothing written yet: the reminder is kept for when it is
    _offerCalendar();
  }

  /// A separate tap, so the browser lets the calendar file download (iPhone needs that).
  void _offerCalendar() {
    final at = remindAt!;
    showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        icon: const Icon(Icons.event_available_outlined),
        title: const Text('Add it to your calendar'),
        content: Text('Your calendar will remind you ${reminderLabel(context, at)}.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Not now')),
          FilledButton(
            onPressed: () {
              Navigator.pop(ctx);
              _addToCalendar();
            },
            child: const Text('Add to calendar'),
          ),
        ],
      ),
    );
  }

  Future<void> _addToCalendar() async {
    _save();
    final n = widget.store.noteById(id ?? '');
    if (n == null || n.remindAt == null) return;
    final ok = await addToCalendar(id: n.id, title: n.title, details: n.body, at: n.remindAt!);
    if (!ok && mounted) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text("Couldn't open a calendar app on this device")));
    }
  }

  void _set(VoidCallback change) {
    setState(change);
    _save();
  }

  void _toggleList() {
    _text.toggleList();
    _onEdit();
  }

  void _clearReminder() {
    setState(() => remindAt = null);
    _save();
  }

  void _delete() {
    final n = id == null ? null : widget.store.removeNote(id!);
    Navigator.pop(context);
    if (n == null) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(
        content: Text('Deleted "${n.title}"'),
        action: SnackBarAction(label: 'Undo', onPressed: () => widget.store.restoreNote(n)),
      ));
  }

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context);
    final scheme = t.colorScheme;
    final palette = widget.store.settings.palette;
    final rule = BorderSide(color: scheme.outlineVariant);
    return Scaffold(
      body: NotebookPage(
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          SizedBox(
            height: 60,
            child: Row(children: [
              const SizedBox(width: gutter, child: Center(child: BackButton())),
              const Spacer(),
              IconButton(
                tooltip: pinned ? 'Unpin note' : 'Pin note',
                icon: Icon(pinned ? Icons.push_pin : Icons.push_pin_outlined, color: pinned ? scheme.primary : null),
                onPressed: () => _set(() => pinned = !pinned),
              ),
              IconButton(
                tooltip: remindAt == null ? 'Add reminder' : 'Change reminder',
                icon: Icon(remindAt == null ? Icons.notification_add_outlined : Icons.edit_notifications_outlined),
                onPressed: _pickReminder,
              ),
              IconButton(tooltip: 'Delete note', icon: const Icon(Icons.delete_outline), onPressed: _delete),
              const SizedBox(width: 8),
            ]),
          ),
          Container(
            decoration: BoxDecoration(border: Border(bottom: rule)),
            child: Row(children: [
              if (color != 0) SizedBox(width: 8, height: 34, child: _PageTab(noteColor(palette, color))),
              SizedBox(width: color == 0 ? textStart : textStart - 8),
              Expanded(
                child: TextField(
                  controller: _heading,
                  autofocus: id == null,
                  textCapitalization: TextCapitalization.sentences,
                  textInputAction: TextInputAction.next,
                  style: t.textTheme.headlineMedium,
                  decoration: InputDecoration(
                    hintText: 'Title',
                    hintStyle: t.textTheme.headlineMedium!.copyWith(color: scheme.outline),
                    border: InputBorder.none,
                  ),
                  onChanged: (_) => _onEdit(),
                ),
              ),
              const SizedBox(width: 20),
            ]),
          ),
          if (remindAt != null)
            RuledRow(
              margin: Icon(Icons.notifications_active_outlined, size: 20, color: scheme.primary),
              child: Row(children: [
                Expanded(child: Text(reminderLabel(context, remindAt!), style: TextStyle(color: scheme.primary))),
                TextButton(onPressed: _addToCalendar, child: const Text('Add to calendar')),
                IconButton(tooltip: 'Remove reminder', icon: const Icon(Icons.close, size: 18), onPressed: _clearReminder),
              ]),
            ),
          Expanded(
            child: RuledTextField(
              controller: _text,
              gutter: gutter,
              textStart: textStart,
              hint: 'Start writing',
              onChanged: _onEdit,
            ),
          ),
          Container(
            decoration: BoxDecoration(color: scheme.surface, border: Border(top: rule)),
            padding: const EdgeInsets.symmetric(vertical: 4),
            child: Row(children: [
              SizedBox(
                width: gutter,
                child: IconButton(
                  tooltip: 'Tick boxes on or off',
                  icon: const Icon(Icons.checklist),
                  color: scheme.primary,
                  onPressed: _toggleList,
                ),
              ),
              const Spacer(),
              for (var i = 0; i <= noteColors; i++) _swatch(i, i == 0 ? null : noteColor(palette, i), scheme),
              const SizedBox(width: 10),
            ]),
          ),
        ]),
      ),
    );
  }

  Widget _swatch(int i, Color? c, ColorScheme scheme) => Semantics(
        button: true,
        selected: color == i,
        label: i == 0 ? 'No colour' : 'Colour $i',
        child: InkResponse(
          radius: 22,
          onTap: () => _set(() => color = i),
          child: SizedBox(
            width: 42,
            height: 48,
            child: Center(
              child: Container(
                width: 28,
                height: 28,
                padding: const EdgeInsets.all(3),
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(8),
                  border: Border.all(color: color == i ? scheme.onSurface : Colors.transparent, width: 1.6),
                ),
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    color: c,
                    borderRadius: BorderRadius.circular(5),
                    border: c == null ? Border.all(color: scheme.outline, width: 1.4) : null,
                  ),
                ),
              ),
            ),
          ),
        ),
      );
}
