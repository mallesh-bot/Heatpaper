import 'package:flutter/material.dart';

import '../data/store.dart';
import '../models.dart';
import '../platform/calendar/calendar.dart';
import 'format.dart';

/// Plain notes, each with an optional reminder that goes into the user's calendar.
class NotesScreen extends StatelessWidget {
  const NotesScreen({super.key, required this.store});

  final AppStore store;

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
    return ListenableBuilder(
      listenable: store,
      builder: (context, _) {
        final notes = store.notes;
        return Scaffold(
          backgroundColor: Colors.transparent,
          floatingActionButton: FloatingActionButton.extended(
            onPressed: () => _open(context),
            icon: const Icon(Icons.edit_outlined),
            label: const Text('New note'),
          ),
          body: SafeArea(
            child: Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 640),
                child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                  Padding(
                    padding: const EdgeInsets.fromLTRB(20, 20, 20, 8),
                    child: Text('Notes', style: Theme.of(context).textTheme.headlineSmall),
                  ),
                  Expanded(
                    child: notes.isEmpty
                        ? Center(
                            child: Padding(
                              padding: const EdgeInsets.all(32),
                              child: Column(mainAxisSize: MainAxisSize.min, children: [
                                Icon(Icons.sticky_note_2_outlined, size: 48, color: scheme.primary),
                                const SizedBox(height: 12),
                                Text('No notes yet', style: Theme.of(context).textTheme.titleLarge),
                                const SizedBox(height: 6),
                                Text(
                                  'Jot down ideas, lists or anything to remember. Add a reminder and it goes into your calendar.',
                                  textAlign: TextAlign.center,
                                  style: TextStyle(color: scheme.onSurfaceVariant),
                                ),
                              ]),
                            ),
                          )
                        : ListView.builder(
                            padding: const EdgeInsets.fromLTRB(16, 4, 16, 96),
                            itemCount: notes.length,
                            itemBuilder: (context, i) {
                              final n = notes[i];
                              return _NoteTile(
                                key: ValueKey(n.id),
                                note: n,
                                onTap: () => _open(context, n),
                                onDelete: () => _delete(context, n),
                              );
                            },
                          ),
                  ),
                ]),
              ),
            ),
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

class _NoteTile extends StatelessWidget {
  const _NoteTile({super.key, required this.note, required this.onTap, required this.onDelete});

  final Note note;
  final VoidCallback onTap, onDelete;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final remind = note.remindAt;
    final past = remind != null && remind.isBefore(DateTime.now());
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Dismissible(
        key: ValueKey('dismiss_${note.id}'),
        direction: DismissDirection.endToStart,
        onDismissed: (_) => onDelete(),
        background: Container(
          alignment: Alignment.centerRight,
          padding: const EdgeInsets.only(right: 20),
          decoration: BoxDecoration(color: scheme.errorContainer, borderRadius: BorderRadius.circular(16)),
          child: Icon(Icons.delete_outline, color: scheme.onErrorContainer),
        ),
        child: Material(
          color: scheme.surfaceContainerHigh,
          borderRadius: BorderRadius.circular(16),
          child: InkWell(
            borderRadius: BorderRadius.circular(16),
            onTap: onTap,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(16, 14, 16, 14),
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                const SizedBox(width: double.infinity), // full-width card even for short notes
                Text(note.title, maxLines: 1, overflow: TextOverflow.ellipsis, style: Theme.of(context).textTheme.titleMedium),
                if (note.body.isNotEmpty) ...[
                  const SizedBox(height: 4),
                  Text(note.body, maxLines: 2, overflow: TextOverflow.ellipsis, style: TextStyle(color: scheme.onSurfaceVariant)),
                ],
                if (remind != null) ...[
                  const SizedBox(height: 8),
                  Row(children: [
                    Icon(past ? Icons.notifications_none : Icons.notifications_active_outlined,
                        size: 16, color: past ? scheme.outline : scheme.primary),
                    const SizedBox(width: 4),
                    Text(reminderLabel(context, remind),
                        style: TextStyle(fontSize: 13, color: past ? scheme.outline : scheme.primary)),
                  ]),
                ],
              ]),
            ),
          ),
        ),
      ),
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
  late final _text = TextEditingController(text: widget.store.noteById(id ?? '')?.text ?? '');
  late DateTime? remindAt = widget.store.noteById(id ?? '')?.remindAt;

  void _save() {
    final saved = widget.store.saveNote(id: id, heading: _heading.text, text: _text.text, remindAt: remindAt);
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
    final scheme = Theme.of(context).colorScheme;
    return Scaffold(
      appBar: AppBar(
        title: Text(id == null ? 'New note' : 'Note'),
        actions: [
          IconButton(
            tooltip: remindAt == null ? 'Add reminder' : 'Change reminder',
            icon: Icon(remindAt == null ? Icons.notification_add_outlined : Icons.edit_notifications_outlined),
            onPressed: _pickReminder,
          ),
          IconButton(tooltip: 'Delete note', icon: const Icon(Icons.delete_outline), onPressed: _delete),
        ],
      ),
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 640),
            child: Column(children: [
              if (remindAt != null)
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 4, 16, 0),
                  child: Material(
                    color: scheme.secondaryContainer,
                    borderRadius: BorderRadius.circular(12),
                    child: Padding(
                      padding: const EdgeInsets.fromLTRB(12, 4, 4, 4),
                      child: Row(children: [
                        Icon(Icons.notifications_active_outlined, size: 18, color: scheme.onSecondaryContainer),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(reminderLabel(context, remindAt!), style: TextStyle(color: scheme.onSecondaryContainer)),
                        ),
                        TextButton(onPressed: _addToCalendar, child: const Text('Add to calendar')),
                        IconButton(tooltip: 'Remove reminder', icon: const Icon(Icons.close, size: 18), onPressed: _clearReminder),
                      ]),
                    ),
                  ),
                ),
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 8, 20, 0),
                child: TextField(
                  controller: _heading,
                  autofocus: id == null,
                  textCapitalization: TextCapitalization.sentences,
                  textInputAction: TextInputAction.next,
                  style: Theme.of(context).textTheme.headlineSmall,
                  decoration: const InputDecoration(hintText: 'Heading', border: InputBorder.none),
                  onChanged: (_) => _onEdit(),
                ),
              ),
              Expanded(
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(20, 0, 20, 16),
                  child: TextField(
                    controller: _text,
                    maxLines: null,
                    expands: true,
                    textAlignVertical: TextAlignVertical.top,
                    textCapitalization: TextCapitalization.sentences,
                    keyboardType: TextInputType.multiline,
                    style: Theme.of(context).textTheme.bodyLarge,
                    decoration: const InputDecoration(hintText: 'Description', border: InputBorder.none),
                    onChanged: (_) => _onEdit(),
                  ),
                ),
              ),
            ]),
          ),
        ),
      ),
    );
  }
}
