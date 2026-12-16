import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../data/store.dart';
import '../heatmap/logic.dart';
import '../models.dart';
import 'format.dart';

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
    return ListenableBuilder(
      listenable: widget.store,
      builder: (context, _) {
        final store = widget.store;
        final tasks = store.tasksFor(day);
        final p = store.progressOf(day);
        final stats = computeStats(store.settings, widget.today, store.progressOf);
        final isToday = day == widget.today;
        final inRange = !day.isBefore(store.settings.start) && !day.isAfter(store.settings.end);

        return SafeArea(
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 640),
              child: Column(
                children: [
                  // ---- date header
                  Padding(
                    padding: const EdgeInsets.fromLTRB(8, 12, 8, 0),
                    child: Row(children: [
                      IconButton(
                        tooltip: 'Previous day',
                        icon: const Icon(Icons.chevron_left),
                        onPressed: () => setState(() => day = addDays(day, -1)),
                      ),
                      Expanded(
                        child: Column(children: [
                          Text(relativeDay(day, widget.today), style: Theme.of(context).textTheme.headlineSmall),
                          Text(shortDate(day), style: TextStyle(color: scheme.onSurfaceVariant)),
                        ]),
                      ),
                      IconButton(
                        tooltip: 'Next day',
                        icon: const Icon(Icons.chevron_right),
                        onPressed: () => setState(() => day = addDays(day, 1)),
                      ),
                    ]),
                  ),
                  if (!isToday)
                    TextButton.icon(
                      onPressed: () => setState(() => day = widget.today),
                      icon: const Icon(Icons.today, size: 18),
                      label: const Text('Back to today'),
                    ),

                  // ---- summary card
                  Padding(
                    padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
                    child: _SummaryCard(progress: p, streak: stats.currentStreak, inRange: inRange),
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
                        : ReorderableListView.builder(
                            padding: const EdgeInsets.fromLTRB(16, 4, 16, 16),
                            itemCount: tasks.length,
                            buildDefaultDragHandles: false,
                            onReorderItem: (a, b) => store.reorder(day, a, b),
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

                  // ---- add field
                  Padding(
                    padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
                    child: Row(children: [
                      Expanded(
                        child: TextField(
                          controller: _input,
                          focusNode: _focus,
                          textCapitalization: TextCapitalization.sentences,
                          textInputAction: TextInputAction.done,
                          onSubmitted: (_) => _add(),
                          decoration: InputDecoration(
                            hintText: 'Add a task',
                            prefixIcon: const Icon(Icons.add),
                            filled: true,
                            border: OutlineInputBorder(borderRadius: BorderRadius.circular(16), borderSide: BorderSide.none),
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      IconButton.filled(
                        tooltip: 'Add task',
                        onPressed: _add,
                        icon: const Icon(Icons.arrow_upward),
                      ),
                    ]),
                  ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }
}

class _SummaryCard extends StatelessWidget {
  const _SummaryCard({required this.progress, required this.streak, required this.inRange});

  final Progress progress;
  final int streak;
  final bool inRange;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final ratio = progress.total == 0 ? 0.0 : progress.done / progress.total;
    final pct = (ratio * 100).round();
    final message = progress.total == 0
        ? 'Add the few tasks that matter today'
        : progress.done == progress.total
            ? 'All done. Great day!'
            : '${progress.total - progress.done} to go';
    return Card(
      elevation: 0,
      color: scheme.primaryContainer,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Row(children: [
          SizedBox(
            width: 64,
            height: 64,
            child: Stack(alignment: Alignment.center, children: [
              SizedBox.expand(
                child: CircularProgressIndicator(
                  value: ratio,
                  strokeWidth: 7,
                  strokeCap: StrokeCap.round,
                  backgroundColor: scheme.onPrimaryContainer.withValues(alpha: 0.12),
                  color: scheme.primary,
                ),
              ),
              Text('$pct%', style: TextStyle(fontWeight: FontWeight.w700, color: scheme.onPrimaryContainer)),
            ]),
          ),
          const SizedBox(width: 16),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text('${progress.done} of ${progress.total} done',
                  style: Theme.of(context).textTheme.titleMedium?.copyWith(color: scheme.onPrimaryContainer)),
              const SizedBox(height: 2),
              Text(inRange ? message : 'Outside your goal dates',
                  style: TextStyle(color: scheme.onPrimaryContainer.withValues(alpha: 0.8))),
            ]),
          ),
          Column(children: [
            Icon(Icons.local_fire_department_rounded, color: streak > 0 ? Colors.orange : scheme.outline),
            Text('$streak', style: TextStyle(fontWeight: FontWeight.w700, color: scheme.onPrimaryContainer)),
          ]),
        ]),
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
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Dismissible(
        key: ValueKey('dismiss_${task.id}'),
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
            onTap: onToggle,
            onLongPress: onEdit,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 4),
              child: Row(children: [
                Checkbox(
                  value: task.done,
                  onChanged: (_) => onToggle(),
                  shape: const CircleBorder(),
                ),
                Expanded(
                  child: AnimatedDefaultTextStyle(
                    duration: const Duration(milliseconds: 150),
                    style: Theme.of(context).textTheme.bodyLarge!.copyWith(
                          decoration: task.done ? TextDecoration.lineThrough : null,
                          color: task.done ? scheme.onSurfaceVariant : scheme.onSurface,
                        ),
                    child: Text(task.title),
                  ),
                ),
                PopupMenuButton<String>(
                  tooltip: 'More',
                  icon: Icon(Icons.more_vert, color: scheme.onSurfaceVariant),
                  onSelected: (v) => v == 'edit' ? onEdit() : onDelete(),
                  itemBuilder: (_) => const [
                    PopupMenuItem(value: 'edit', child: Text('Edit')),
                    PopupMenuItem(value: 'delete', child: Text('Delete')),
                  ],
                ),
                ReorderableDragStartListener(
                  index: index,
                  child: Padding(
                    padding: const EdgeInsets.all(8),
                    child: Icon(Icons.drag_indicator, color: scheme.outline),
                  ),
                ),
              ]),
            ),
          ),
        ),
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
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(32),
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          Icon(Icons.wb_sunny_outlined, size: 48, color: scheme.primary),
          const SizedBox(height: 12),
          Text(isToday ? 'Plan your day' : 'No tasks this day', style: Theme.of(context).textTheme.titleLarge),
          const SizedBox(height: 6),
          Text(
            'Add the 3 to 5 things that matter most. Tick them off and your heatmap fills in.',
            textAlign: TextAlign.center,
            style: TextStyle(color: scheme.onSurfaceVariant),
          ),
          const SizedBox(height: 16),
          OutlinedButton.icon(
            onPressed: onCarryOver,
            icon: const Icon(Icons.redo),
            label: const Text('Bring over unfinished tasks'),
          ),
        ]),
      ),
    );
  }
}
