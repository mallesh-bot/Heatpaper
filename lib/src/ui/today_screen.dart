import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../data/store.dart';
import '../heatmap/logic.dart';
import '../heatmap/palette.dart';
import '../models.dart';
import 'format.dart';
import 'notebook.dart';

class TodayScreen extends StatefulWidget {
  const TodayScreen({super.key, required this.store, required this.today});

  final AppStore store;
  final DateTime today;

  @override
  State<TodayScreen> createState() => _TodayScreenState();
}

class _TodayScreenState extends State<TodayScreen> {
  late DateTime day = widget.today;
  final _input = TextEditingController();
  final _focus = FocusNode();

  @override
  void didUpdateWidget(TodayScreen old) {
    super.didUpdateWidget(old);
    if (old.today != widget.today && day == old.today) day = widget.today; // follow midnight rollover
  }

  @override
  void dispose() {
    _input.dispose();
    _focus.dispose();
    super.dispose();
  }

  void _add() {
    if (_input.text.trim().isEmpty) return;
    widget.store.addTask(day, _input.text);
    _input.clear();
    _focus.requestFocus();
  }

  Future<void> _edit(Task t) async {
    final c = TextEditingController(text: t.title);
    final result = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Edit task'),
        content: TextField(
          controller: c,
          autofocus: true,
          textCapitalization: TextCapitalization.sentences,
          onSubmitted: (v) => Navigator.pop(ctx, v),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancel')),
          FilledButton(onPressed: () => Navigator.pop(ctx, c.text), child: const Text('Save')),
        ],
      ),
    );
    if (result != null) widget.store.rename(day, t.id, result);
  }

  void _delete(Task t) {
    final removed = widget.store.remove(day, t.id);
    if (removed == null) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(
        content: Text('Deleted "${t.title}"'),
        action: SnackBarAction(label: 'Undo', onPressed: () => widget.store.restore(day, removed.$1, removed.$2)),
      ));
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final muted = TextStyle(color: scheme.onSurfaceVariant);
    return ListenableBuilder(
      listenable: widget.store,
      builder: (context, _) {
        final store = widget.store;
        final tasks = store.tasksFor(day);
        final p = store.progressOf(day);
        final stats = computeStats(store.settings, widget.today, store.progressOf);
        final isToday = day == widget.today;
        final inRange = !day.isBefore(store.settings.start) && !day.isAfter(store.settings.end);

        final left = p.total - p.done;
        final summary = !inRange
            ? 'Outside your goal dates'
            : p.total == 0
                ? 'Nothing planned yet'
                : left == 0
                    ? 'All ${p.total} done'
                    : '${p.done} of ${p.total} done, $left to go';
        final streak = stats.currentStreak;

        return NotebookPage(
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            PageTitle(
              relativeDay(day, widget.today),
              subtitle: shortDate(day),
              actions: [
                IconButton(
                  tooltip: 'Previous day',
                  icon: const Icon(Icons.chevron_left),
                  onPressed: () => setState(() => day = addDays(day, -1)),
                ),
                IconButton(
                  tooltip: 'Next day',
                  icon: const Icon(Icons.chevron_right),
                  onPressed: () => setState(() => day = addDays(day, 1)),
                ),
              ],
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(textStart, 0, 16, 0),
              child: _WeekStrip(store: store, day: day, today: widget.today, onPick: (d) => setState(() => day = d)),
            ),
            Container(
              constraints: const BoxConstraints(minHeight: rowHeight),
              padding: const EdgeInsets.fromLTRB(textStart, 0, 16, 0),
              decoration: BoxDecoration(border: Border(bottom: BorderSide(color: scheme.outlineVariant))),
              child: Row(children: [
                Expanded(child: Text(summary, style: muted)),
                if (!isToday)
                  TextButton(onPressed: () => setState(() => day = widget.today), child: const Text('Back to today'))
                else if (streak > 0)
                  Text('$streak day streak', style: TextStyle(color: scheme.primary, fontWeight: FontWeight.w600)),
              ]),
            ),

            // ---- tasks
            Expanded(
              child: tasks.isEmpty
                  ? _EmptyState(
                      isToday: isToday,
                      onCarryOver: () {
                        final n = store.carryOverUnfinished(day);
                        ScaffoldMessenger.of(context).showSnackBar(SnackBar(
                          content: Text(n == 0 ? 'Nothing unfinished to bring over' : 'Brought over $n unfinished task${n == 1 ? '' : 's'}'),
                        ));
                      },
                    )
                  : LayoutBuilder(
                      builder: (context, box) => ReorderableListView.builder(
                        itemCount: tasks.length,
                        buildDefaultDragHandles: false,
                        onReorderItem: (a, b) => store.reorder(day, a, b),
                        footer: BlankLines(height: box.maxHeight - tasks.length * (rowHeight + 1)),
                        itemBuilder: (context, i) {
                          final t = tasks[i];
                          return _TaskTile(
                            key: ValueKey(t.id),
                            task: t,
                            index: i,
                            onToggle: () {
                              HapticFeedback.selectionClick();
                              store.toggle(day, t.id);
                            },
                            onEdit: () => _edit(t),
                            onDelete: () => _delete(t),
                          );
                        },
                      ),
                    ),
            ),

            // ---- add field
            Container(
              constraints: const BoxConstraints(minHeight: 60),
              decoration: BoxDecoration(border: Border(top: BorderSide(color: scheme.outlineVariant))),
              child: Row(children: [
                SizedBox(width: gutter, child: Icon(Icons.add, color: scheme.primary)),
                const SizedBox(width: textStart - gutter),
                Expanded(
                  child: TextField(
                    controller: _input,
                    focusNode: _focus,
                    textCapitalization: TextCapitalization.sentences,
                    textInputAction: TextInputAction.done,
                    onSubmitted: (_) => _add(),
                    style: Theme.of(context).textTheme.bodyLarge,
                    decoration: InputDecoration(hintText: 'Add a task', hintStyle: muted, border: InputBorder.none),
                  ),
                ),
                IconButton.filled(
                  tooltip: 'Add task',
                  style: IconButton.styleFrom(shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10))),
                  onPressed: _add,
                  icon: const Icon(Icons.arrow_upward),
                ),
                const SizedBox(width: 12),
              ]),
            ),
          ]),
        );
      },
    );
  }
}

/// The week of [day] as a strip cut from the wallpaper, in the wallpaper's own colours. Tap a day to open it.
class _WeekStrip extends StatelessWidget {
  const _WeekStrip({required this.store, required this.day, required this.today, required this.onPick});

  final AppStore store;
  final DateTime day, today;
  final ValueChanged<DateTime> onPick;

  @override
  Widget build(BuildContext context) {
    final s = store.settings;
    final pal = s.palette;
    final monday = addDays(day, 1 - day.weekday);
    return Material(
      color: pal.background,
      borderRadius: BorderRadius.circular(10),
      clipBehavior: Clip.antiAlias,
      child: Row(children: [
        for (var i = 0; i < 7; i++) _cell(addDays(monday, i), s, pal),
      ]),
    );
  }

  Widget _cell(DateTime d, Settings s, Palette pal) {
    final p = store.progressOf(d);
    final picked = d == day;
    return Expanded(
      child: Semantics(
        button: true,
        selected: picked,
        label: '${longDate(d)}, ${p.done} of ${p.total} done',
        excludeSemantics: true,
        child: InkWell(
          onTap: () => onPick(d),
          child: Container(
            color: picked ? pal.label.withValues(alpha: .16) : null,
            padding: const EdgeInsets.symmetric(vertical: 9),
            child: Column(children: [
              Text(weekdays[d.weekday - 1][0],
                  style: TextStyle(fontSize: 12, color: pal.label, fontWeight: picked ? FontWeight.w700 : FontWeight.w400)),
              const SizedBox(height: 6),
              Container(
                width: 28,
                height: 28,
                padding: const EdgeInsets.all(3),
                decoration: d == today
                    ? BoxDecoration(borderRadius: BorderRadius.circular(8), border: Border.all(color: pal.ring, width: 1.6))
                    : null,
                child: DecoratedBox(
                  decoration: BoxDecoration(color: dayColor(d, today, s, pal, store.progressOf), borderRadius: BorderRadius.circular(5)),
                ),
              ),
            ]),
          ),
        ),
      ),
    );
  }
}

class _TaskTile extends StatelessWidget {
  const _TaskTile({
    super.key,
    required this.task,
    required this.index,
    required this.onToggle,
    required this.onEdit,
    required this.onDelete,
  });

  final Task task;
  final int index;
  final VoidCallback onToggle, onEdit, onDelete;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Dismissible(
      key: ValueKey('dismiss_${task.id}'),
      direction: DismissDirection.endToStart,
      onDismissed: (_) => onDelete(),
      background: Container(
        alignment: Alignment.centerRight,
        padding: const EdgeInsets.only(right: 20),
        color: scheme.errorContainer,
        child: Icon(Icons.delete_outline, color: scheme.onErrorContainer),
      ),
      child: RuledRow(
        onTap: onToggle,
        onLongPress: onEdit,
        margin: Checkbox(value: task.done, onChanged: (_) => onToggle()),
        child: Row(children: [
          Expanded(
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 10),
              child: AnimatedDefaultTextStyle(
                duration: const Duration(milliseconds: 200),
                style: Theme.of(context).textTheme.bodyLarge!.copyWith(
                      decoration: task.done ? TextDecoration.lineThrough : null,
                      decorationColor: scheme.primary,
                      color: task.done ? scheme.onSurfaceVariant : scheme.onSurface,
                    ),
                child: Text(task.title),
              ),
            ),
          ),
          PopupMenuButton<String>(
            tooltip: 'More',
            icon: Icon(Icons.more_horiz, size: 20, color: scheme.outline),
            onSelected: (v) => v == 'edit' ? onEdit() : onDelete(),
            itemBuilder: (_) => const [
              PopupMenuItem(value: 'edit', child: Text('Edit')),
              PopupMenuItem(value: 'delete', child: Text('Delete')),
            ],
          ),
          ReorderableDragStartListener(
            index: index,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(4, 14, 14, 14),
              child: Icon(Icons.drag_handle, size: 20, color: scheme.outline),
            ),
          ),
        ]),
      ),
    );
  }
}

class _EmptyState extends StatelessWidget {
  const _EmptyState({required this.isToday, required this.onCarryOver});

  final bool isToday;
  final VoidCallback onCarryOver;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(textStart, 28, 24, 24),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text(isToday ? 'Plan your day' : 'No tasks this day', style: Theme.of(context).textTheme.headlineSmall),
        const SizedBox(height: 8),
        Text(
          'Add the 3 to 5 things that matter most. Tick them off and your heatmap fills in.',
          style: TextStyle(color: scheme.onSurfaceVariant, height: 1.5),
        ),
        const SizedBox(height: 20),
        OutlinedButton.icon(
          onPressed: onCarryOver,
          icon: const Icon(Icons.redo),
          label: const Text('Bring over unfinished tasks'),
        ),
      ]),
    );
  }
}
