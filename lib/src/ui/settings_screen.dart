import 'package:flutter/material.dart';

import '../data/store.dart';
import '../heatmap/palette.dart';
import '../models.dart';
import '../platform/updater.dart';
import 'format.dart';
import 'update_dialog.dart';

class SettingsScreen extends StatelessWidget {
  const SettingsScreen({super.key, required this.store, required this.today, this.updater});

  final AppStore store;
  final DateTime today;
  final Updater? updater;

  Future<void> _checkNow(BuildContext context) async {
    final u = updater!;
    final found = await u.check(force: true);
    if (!context.mounted) return;
    if (found != null) {
      await showUpdateDialog(context, u);
    } else {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
        content: Text(u.phase == UpdatePhase.failed ? (u.error ?? "Couldn't check for updates.") : 'You have the latest version.'),
      ));
    }
  }

  Future<void> _pickDate(BuildContext context, {required bool start}) async {
    final s = store.settings;
    final picked = await showDatePicker(
      context: context,
      initialDate: start ? s.start : s.end,
      firstDate: DateTime(today.year - 2),
      lastDate: DateTime(today.year + 5),
      helpText: start ? 'Goal start date' : 'Goal end date',
    );
    if (picked == null) return;
    store.updateSettings((x) => start ? x.start = dateOnly(picked) : x.end = dateOnly(picked));
  }

  Future<void> _confirmReset(BuildContext context) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Delete all tasks?'),
        content: const Text('This permanently deletes every task and resets your settings on this device. It can\'t be undone.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: Theme.of(ctx).colorScheme.error),
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Delete everything'),
          ),
        ],
      ),
    );
    if (ok == true) store.resetAll(today);
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final text = Theme.of(context).textTheme;
    return ListenableBuilder(
      listenable: store,
      builder: (context, _) {
        final s = store.settings;
        final days = daysBetween(s.start, s.end) + 1;
        return SafeArea(
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 640),
              child: ListView(
                padding: const EdgeInsets.all(20),
                children: [
                  Text('Settings', style: text.headlineSmall),
                  const SizedBox(height: 20),

                  _Section(title: 'Goal dates', subtitle: '$days days', children: [
                    ListTile(
                      leading: const Icon(Icons.play_circle_outline),
                      title: const Text('Start'),
                      subtitle: Text(shortDate(s.start)),
                      onTap: () => _pickDate(context, start: true),
                    ),
                    ListTile(
                      leading: const Icon(Icons.flag_outlined),
                      title: const Text('End'),
                      subtitle: Text(shortDate(s.end)),
                      onTap: () => _pickDate(context, start: false),
                    ),
                  ]),

                  _Section(title: 'Colours', children: [
                    Padding(
                      padding: const EdgeInsets.fromLTRB(16, 4, 16, 16),
                      child: Wrap(spacing: 10, runSpacing: 10, children: [
                        for (final p in palettes)
                          _PaletteChip(
                            palette: p,
                            selected: p.id == s.paletteId,
                            onTap: () => store.updateSettings((x) => x.paletteId = p.id),
                          ),
                      ]),
                    ),
                  ]),

                  _Section(title: 'Layout', children: [
                    Padding(
                      padding: const EdgeInsets.fromLTRB(16, 4, 16, 16),
                      child: SegmentedButton<HeatmapLayout>(
                        segments: const [
                          ButtonSegment(value: HeatmapLayout.months, icon: Icon(Icons.calendar_view_month), label: Text('Months')),
                          ButtonSegment(value: HeatmapLayout.grid, icon: Icon(Icons.grid_on), label: Text('Continuous grid')),
                        ],
                        selected: {s.layout},
                        onSelectionChanged: (v) => store.updateSettings((x) => x.layout = v.first),
                      ),
                    ),
                  ]),

                  _Section(title: 'Account', children: [
                    ListTile(
                      leading: const Icon(Icons.cloud_sync_outlined),
                      title: const Text('Sync with Google'),
                      subtitle: const Text('Coming soon: sign in to keep phone and laptop in sync.'),
                      onTap: () => ScaffoldMessenger.of(context).showSnackBar(
                        const SnackBar(content: Text('Google sync is coming in the next update.')),
                      ),
                    ),
                  ]),

                  if (updater != null && Updater.isSupported) _AboutSection(updater: updater!, onCheck: () => _checkNow(context)),

                  _Section(title: 'Data', children: [
                    ListTile(
                      leading: Icon(Icons.delete_forever_outlined, color: scheme.error),
                      title: Text('Delete all tasks', style: TextStyle(color: scheme.error)),
                      onTap: () => _confirmReset(context),
                    ),
                  ]),
                ],
              ),
            ),
          ),
        );
      },
    );
  }
}

class _AboutSection extends StatefulWidget {
  const _AboutSection({required this.updater, required this.onCheck});

  final Updater updater;
  final VoidCallback onCheck;

  @override
  State<_AboutSection> createState() => _AboutSectionState();
}

class _AboutSectionState extends State<_AboutSection> {
  @override
  void initState() {
    super.initState();
    widget.updater.loadVersion();
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: widget.updater,
      builder: (context, _) {
        final u = widget.updater;
        final checking = u.phase == UpdatePhase.checking;
        return _Section(title: 'About', children: [
          ListTile(
            leading: const Icon(Icons.info_outline),
            title: const Text('Heatpaper'),
            subtitle: Text(u.currentVersion.isEmpty ? ' ' : 'Version ${u.currentVersion}'),
          ),
          ListTile(
            leading: checking
                ? const SizedBox(width: 24, height: 24, child: Padding(padding: EdgeInsets.all(2), child: CircularProgressIndicator(strokeWidth: 2.5)))
                : const Icon(Icons.system_update_outlined),
            title: const Text('Check for updates'),
            subtitle: const Text('Updates download from GitHub and install in one tap.'),
            enabled: !checking,
            onTap: widget.onCheck,
          ),
        ]);
      },
    );
  }
}

class _Section extends StatelessWidget {
  const _Section({required this.title, this.subtitle, required this.children});

  final String title;
  final String? subtitle;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.only(bottom: 16),
      child: Card(
        elevation: 0,
        color: scheme.surfaceContainerLow,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
        clipBehavior: Clip.antiAlias,
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 16, 16, 4),
            child: Row(children: [
              Text(title, style: Theme.of(context).textTheme.titleMedium),
              const Spacer(),
              if (subtitle != null) Text(subtitle!, style: TextStyle(color: scheme.onSurfaceVariant)),
            ]),
          ),
          ...children,
        ]),
      ),
    );
  }
}

class _PaletteChip extends StatelessWidget {
  const _PaletteChip({required this.palette, required this.selected, required this.onTap});

  final Palette palette;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(14),
      child: Container(
        padding: const EdgeInsets.all(10),
        decoration: BoxDecoration(
          color: palette.background,
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: selected ? scheme.primary : Colors.transparent, width: 3),
        ),
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          Row(mainAxisSize: MainAxisSize.min, children: [
            for (final c in [palette.missed, ...palette.shades])
              Container(
                width: 14,
                height: 14,
                margin: const EdgeInsets.all(2),
                decoration: BoxDecoration(color: c, borderRadius: BorderRadius.circular(4)),
              ),
          ]),
          const SizedBox(height: 6),
          Text(palette.name, style: TextStyle(color: palette.label, fontSize: 12, fontWeight: FontWeight.w600)),
        ]),
      ),
    );
  }
}
