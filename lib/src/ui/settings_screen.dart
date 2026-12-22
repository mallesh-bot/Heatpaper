import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../data/store.dart';
import '../heatmap/palette.dart';
import '../models.dart';
import '../platform/desktop.dart';
import '../platform/updater.dart';
import '../platform/wallpaper_bridge.dart';
import '../platform/widget_uploader.dart';
import '../sync/sync_service.dart';
import '../links.dart';
import 'format.dart';
import 'iphone_widget.dart';
import 'notebook.dart';
import 'update_dialog.dart';

class SettingsScreen extends StatelessWidget {
  const SettingsScreen({
    super.key,
    required this.store,
    required this.today,
    this.updater,
    this.wallpaper,
    this.sync,
    this.phoneWidget,
  });

  final AppStore store;
  final DateTime today;
  final Updater? updater;
  final WallpaperBridge? wallpaper;
  final SyncService? sync;
  final WidgetUploader? phoneWidget;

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
        content: Text('This permanently deletes every task and resets your settings '
            '${sync?.signedIn == true ? 'on all your synced devices' : 'on this device'}. It can\'t be undone.'),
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
    return ListenableBuilder(
      listenable: store,
      builder: (context, _) {
        final s = store.settings;
        final days = daysBetween(s.start, s.end) + 1;
        return NotebookPage(
          child: ListTileTheme.merge(
            contentPadding: const EdgeInsets.only(left: 14, right: 16),
            minLeadingWidth: 24,
            horizontalTitleGap: textStart - 14 - 24,
            child: Material(
              type: MaterialType.transparency,
              child: ListView(
                padding: const EdgeInsets.only(bottom: 24),
                children: [
                  const PageTitle('Settings'),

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
                      padding: const EdgeInsets.fromLTRB(textStart, 4, 16, 16),
                      child: Wrap(spacing: 10, runSpacing: 10, children: [
                        for (final p in palettes)
                          PaletteChip(
                            palette: p,
                            selected: p.id == s.paletteId,
                            onTap: () => store.updateSettings((x) => x.paletteId = p.id),
                          ),
                        PaletteChip(
                          palette: customPalette(Color(s.customColor)),
                          selected: s.paletteId == 'custom',
                          onTap: () async {
                            final c = await pickColour(context, Color(s.customColor));
                            if (c != null) {
                              store.updateSettings((x) => x
                                ..customColor = c.toARGB32()
                                ..paletteId = 'custom');
                            }
                          },
                        ),
                      ]),
                    ),
                  ]),

                  _Section(title: 'Layout', children: [
                    Padding(
                      padding: const EdgeInsets.fromLTRB(textStart, 4, 16, 16),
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

                  if (Desktop.isDesktop) _WindowsSection(wallpaper: wallpaper),

                  _DevicesSection(store: store),

                  if (sync != null) _SyncSection(sync: sync!),

                  if (phoneWidget != null)
                    IphoneWidgetSection(uploader: phoneWidget!, card: (t, c) => _Section(title: t, children: c)),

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

class _WindowsSection extends StatefulWidget {
  const _WindowsSection({this.wallpaper});

  final WallpaperBridge? wallpaper;

  @override
  State<_WindowsSection> createState() => _WindowsSectionState();
}

class _WindowsSectionState extends State<_WindowsSection> {
  bool? wallpaperOn;
  bool? startAtLogin;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final w = await widget.wallpaper?.isActive() ?? false;
    final s = await Desktop.startAtLogin();
    if (mounted) {
      setState(() {
        wallpaperOn = w;
        startAtLogin = s;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    return _Section(title: Desktop.isMac ? 'This Mac' : 'This PC', children: [
      SwitchListTile(
        secondary: const Icon(Icons.wallpaper_outlined),
        title: const Text('Heatmap as desktop wallpaper'),
        subtitle: const Text('Turning it off brings your old wallpaper back.'),
        value: wallpaperOn ?? false,
        onChanged: wallpaperOn == null
            ? null
            : (v) async {
                setState(() => wallpaperOn = v);
                v ? await widget.wallpaper?.open() : await widget.wallpaper?.turnOff();
              },
      ),
      if (Desktop.managesStartup)
      SwitchListTile(
        secondary: const Icon(Icons.power_settings_new),
        title: Text(Desktop.isMac ? 'Open at login' : 'Start with Windows'),
        subtitle: Text(Desktop.isMac ? 'Runs in the menu bar so the wallpaper stays current.' : 'Runs in the tray so the wallpaper stays current.'),
        value: startAtLogin ?? false,
        onChanged: startAtLogin == null
            ? null
            : (v) async {
                setState(() => startAtLogin = v);
                await Desktop.setStartAtLogin(v);
              },
      ),
      ListTile(
        leading: const Icon(Icons.logout),
        title: const Text('Quit Heatpaper'),
        subtitle: Text(Desktop.isMac ? 'Closing the window keeps it in the menu bar.' : 'Closing the window only hides it to the tray.'),
        onTap: Desktop.quit,
      ),
    ]);
  }
}

class _SyncSection extends StatelessWidget {
  const _SyncSection({required this.sync});

  final SyncService sync;

  static String _ago(DateTime t) {
    final d = DateTime.now().difference(t);
    if (d.inSeconds < 60) return 'just now';
    if (d.inMinutes < 60) return '${d.inMinutes} min ago';
    if (d.inHours < 24) return '${d.inHours} h ago';
    return '${d.inDays} days ago';
  }

  Future<void> _confirmSignOut(BuildContext context) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Stop syncing?'),
        content: const Text('Your tasks stay on this device and in your Google Drive. Changes just stop syncing until you sign in again.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Sign out')),
        ],
      ),
    );
    if (ok == true) await sync.signOut();
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return ListenableBuilder(
      listenable: sync,
      builder: (context, _) {
        if (!sync.signedIn) {
          final busy = sync.state == SyncState.signingIn;
          return _Section(title: 'Sync', children: [
            ListTile(
              leading: const Icon(Icons.cloud_sync_outlined),
              title: const Text('Keep your phone and laptop in sync'),
              subtitle: Text(sync.error ??
                  'Sign in with the same Google account on each device. Your tasks are kept in a private Heatpaper folder in your own Google Drive.',
                  style: sync.error == null ? null : TextStyle(color: scheme.error)),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(textStart, 0, 16, 16),
              child: FilledButton.icon(
                onPressed: busy ? null : sync.signIn,
                icon: busy
                    ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2))
                    : const Icon(Icons.login),
                label: Text(busy ? (kIsWeb ? 'Signing in…' : 'Finish signing in in your browser…') : 'Sign in with Google'),
              ),
            ),
          ]);
        }
        final (icon, status, color) = switch (sync.state) {
          SyncState.syncing => (Icons.sync, 'Syncing…', null),
          SyncState.paused => (Icons.cloud_sync_outlined, sync.error ?? 'Paused. Tap ↻ to sync.', scheme.onSurfaceVariant),
          SyncState.offline => (Icons.cloud_off_outlined, 'Offline. Will sync when you\'re back online.', scheme.onSurfaceVariant),
          SyncState.error => (Icons.error_outline, sync.error ?? 'Sync failed. Will try again soon.', scheme.error),
          _ => (Icons.cloud_done_outlined, sync.lastSynced == null ? 'Synced' : 'Synced ${_ago(sync.lastSynced!)}', null),
        };
        return _Section(title: 'Sync', children: [
          ListTile(
            leading: Icon(icon, color: color),
            title: Text(sync.email ?? 'Signed in'),
            subtitle: Text(status, style: color == null ? null : TextStyle(color: color)),
            trailing: IconButton(
              tooltip: 'Sync now',
              icon: const Icon(Icons.refresh),
              onPressed: sync.state == SyncState.syncing ? null : sync.syncFromTap,
            ),
          ),
          ListTile(
            leading: const Icon(Icons.logout),
            title: const Text('Sign out'),
            onTap: () => _confirmSignOut(context),
          ),
        ]);
      },
    );
  }
}

class _DevicesSection extends StatelessWidget {
  const _DevicesSection({required this.store});

  final AppStore store;

  @override
  Widget build(BuildContext context) {
    final d = store.settings.devices;
    final onPhone = !Desktop.isDesktop;
    final other = onPhone ? 'laptop' : 'phone (Android)';
    final link = onPhone ? releasesPage : androidDownload;
    return _Section(title: 'Your devices', children: [
      Padding(
        padding: const EdgeInsets.fromLTRB(textStart, 4, 16, 8),
        child: SegmentedButton<DeviceUse>(
          segments: const [
            ButtonSegment(value: DeviceUse.phone, icon: Icon(Icons.smartphone), label: Text('Phone')),
            ButtonSegment(value: DeviceUse.laptop, icon: Icon(Icons.laptop), label: Text('Laptop')),
            ButtonSegment(value: DeviceUse.both, icon: Icon(Icons.devices), label: Text('Both')),
          ],
          selected: {d},
          onSelectionChanged: (v) => store.updateSettings((x) => x.devices = v.first),
        ),
      ),
      if (d == DeviceUse.both || (onPhone ? d == DeviceUse.laptop : d == DeviceUse.phone))
        ListTile(
          leading: const Icon(Icons.download_outlined),
          title: Text('Get Heatpaper on your $other'),
          subtitle: Text(link, maxLines: 1, overflow: TextOverflow.ellipsis),
          trailing: const Icon(Icons.copy, size: 20),
          onTap: () {
            Clipboard.setData(ClipboardData(text: link));
            ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Download link copied')));
          },
        ),
    ]);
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
          if (Updater.selfUpdates) ListTile(
            leading: checking
                ? const SizedBox(width: 24, height: 24, child: Padding(padding: EdgeInsets.all(2), child: CircularProgressIndicator(strokeWidth: 2.5)))
                : const Icon(Icons.system_update_outlined),
            title: const Text('Check for updates'),
            subtitle: Text(!kIsWeb && defaultTargetPlatform == TargetPlatform.android ? 'Updates download in your browser. Tap the download to install.' : 'Updates download from GitHub and install in one tap.'),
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
    return Container(
      padding: const EdgeInsets.only(bottom: 8),
      decoration: BoxDecoration(border: Border(top: BorderSide(color: scheme.outlineVariant))),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(textStart, 20, 16, 6),
          child: Row(crossAxisAlignment: CrossAxisAlignment.baseline, textBaseline: TextBaseline.alphabetic, children: [
            Expanded(child: Text(title, style: Theme.of(context).textTheme.titleLarge)),
            if (subtitle != null) Text(subtitle!, style: TextStyle(color: scheme.onSurfaceVariant)),
          ]),
        ),
        ...children,
      ]),
    );
  }
}

class PaletteChip extends StatelessWidget {
  const PaletteChip({super.key, required this.palette, required this.selected, required this.onTap});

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

/// Hue and strength sliders with a live preview; returns the picked colour or null.
Future<Color?> pickColour(BuildContext context, Color start) {
  var hsl = HSLColor.fromColor(start).withLightness(.5);
  const hues = [Color(0xFFFF0000), Color(0xFFFFFF00), Color(0xFF00FF00), Color(0xFF00FFFF), Color(0xFF0000FF), Color(0xFFFF00FF), Color(0xFFFF0000)];
  return showDialog<Color>(
    context: context,
    builder: (ctx) => StatefulBuilder(
      builder: (ctx, set) {
        Widget track(List<Color> colors, double value, double max, String label, ValueChanged<double> on) => Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(label, style: Theme.of(ctx).textTheme.labelLarge),
                Stack(alignment: Alignment.center, children: [
                  Container(
                    height: 14,
                    margin: const EdgeInsets.symmetric(horizontal: 24),
                    decoration: BoxDecoration(gradient: LinearGradient(colors: colors), borderRadius: BorderRadius.circular(7)),
                  ),
                  SliderTheme(
                    data: SliderTheme.of(ctx).copyWith(activeTrackColor: Colors.transparent, inactiveTrackColor: Colors.transparent),
                    child: Slider(value: value, max: max, label: label, onChanged: (v) => set(() => on(v))),
                  ),
                ]),
              ],
            );
        return AlertDialog(
          title: const Text('Your colour'),
          content: SizedBox(
            width: 320,
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              PaletteChip(palette: customPalette(hsl.toColor()), selected: false, onTap: () {}),
              const SizedBox(height: 16),
              track(hues, hsl.hue, 359.9, 'Hue', (v) => hsl = hsl.withHue(v)),
              track([hsl.withSaturation(0).toColor(), hsl.withSaturation(1).toColor()], hsl.saturation, 1, 'Strength',
                  (v) => hsl = hsl.withSaturation(v)),
            ]),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancel')),
            FilledButton(onPressed: () => Navigator.pop(ctx, hsl.toColor()), child: const Text('Use this colour')),
          ],
        );
      },
    ),
  );
}
