import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import '../data/store.dart';
import '../heatmap/logic.dart';
import '../heatmap/painter.dart';
import '../heatmap/palette.dart';
import '../platform/save_image/save_image.dart';
import '../platform/wallpaper_bridge.dart';
import 'widget_help.dart';

class HeatmapScreen extends StatefulWidget {
  const HeatmapScreen({super.key, required this.store, required this.today, this.wallpaper});

  final AppStore store;
  final DateTime today;
  final WallpaperBridge? wallpaper;

  @override
  State<HeatmapScreen> createState() => _HeatmapScreenState();
}

class _HeatmapScreenState extends State<HeatmapScreen> with WidgetsBindingObserver {
  bool phone = true;
  bool? wallpaperOn; // null = unknown / not supported

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _checkWallpaper();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) _checkWallpaper(); // back from the system wallpaper screen
  }

  Future<void> _checkWallpaper() async {
    final w = widget.wallpaper;
    if (w == null || !WallpaperBridge.isSupported) return;
    final on = await w.isActive();
    if (mounted) setState(() => wallpaperOn = on);
  }

  bool _saving = false;

  /// Web (iPhone): no app can set the wallpaper there, so make an image of today's heatmap,
  /// sized for this screen, and hand it to the share sheet ("Save Image" → Photos).
  Future<void> _saveImage() async {
    setState(() => _saving = true);
    try {
      final mq = MediaQuery.of(context);
      final dpr = mq.devicePixelRatio;
      final portrait = mq.size.width < 700;
      final size = portrait ? Size(mq.size.width * dpr, mq.size.height * dpr) : const Size(2560, 1440);
      final st = widget.store.settings;
      final painter = HeatmapPainter(
        settings: st,
        palette: paletteById(st.paletteId),
        today: widget.today,
        progressOf: widget.store.progressOf,
        layout: st.layout,
        revision: widget.store.revision,
      );
      final png = await renderWallpaperPng(painter, size);
      await savePng(png, 'heatpaper-${widget.today.year}-${widget.today.month}-${widget.today.day}.png');
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Widget _saveImageCard(ColorScheme scheme) {
    final iphone = defaultTargetPlatform == TargetPlatform.iOS;
    return Card(
      elevation: 0,
      color: scheme.primaryContainer,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(children: [
            Icon(Icons.wallpaper, color: scheme.onPrimaryContainer),
            const SizedBox(width: 12),
            Expanded(
              child: Text('Use it as your wallpaper',
                  style: Theme.of(context).textTheme.titleSmall?.copyWith(color: scheme.onPrimaryContainer)),
            ),
            FilledButton.icon(
              onPressed: _saving ? null : _saveImage,
              icon: _saving
                  ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2))
                  : const Icon(Icons.download),
              label: const Text('Save image'),
            ),
          ]),
          const SizedBox(height: 8),
          Text(
            iphone
                ? 'Tap Save image, then "Save Image". In Photos, open it, tap Share → Use as Wallpaper. Save a fresh one whenever you like.'
                : 'Saves a picture of your heatmap sized for this screen. Set it as your wallpaper from your photos or downloads.',
            style: TextStyle(color: scheme.onPrimaryContainer),
          ),
        ]),
      ),
    );
  }

  /// iPhone: apps can't set the wallpaper there, so the heatmap lives in a widget.
  Widget _widgetCard(ColorScheme scheme) {
    final on = wallpaperOn == true;
    final fg = on ? scheme.onSecondaryContainer : scheme.onPrimaryContainer;
    return Card(
      elevation: 0,
      color: on ? scheme.secondaryContainer : scheme.primaryContainer,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Row(children: [
          Icon(on ? Icons.check_circle : Icons.widgets_outlined, color: fg),
          const SizedBox(width: 12),
          Expanded(
            child: Text(
              on
                  ? 'Your widget is live. It updates as you tick tasks.'
                  : 'Add the Heatpaper widget to your Home Screen or Lock Screen. It updates by itself.',
              style: TextStyle(color: fg),
            ),
          ),
          const SizedBox(width: 8),
          on
              ? TextButton(onPressed: () => showWidgetHelp(context), child: const Text('How'))
              : FilledButton(onPressed: () => showWidgetHelp(context), child: const Text('Show me')),
        ]),
      ),
    );
  }

  Widget _wallpaperCard(ColorScheme scheme) {
    final on = wallpaperOn == true;
    return Card(
      elevation: 0,
      color: on ? scheme.secondaryContainer : scheme.primaryContainer,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Row(children: [
          Icon(on ? Icons.check_circle : Icons.wallpaper, color: on ? scheme.onSecondaryContainer : scheme.onPrimaryContainer),
          const SizedBox(width: 12),
          Expanded(
            child: Text(
              on ? 'Your wallpaper is live. It updates as you tick tasks.' : 'Make this your wallpaper. It updates by itself.',
              style: TextStyle(color: on ? scheme.onSecondaryContainer : scheme.onPrimaryContainer),
            ),
          ),
          const SizedBox(width: 8),
          if (on && WallpaperBridge.canTurnOff)
            TextButton(
              onPressed: () async {
                await widget.wallpaper!.turnOff();
                _checkWallpaper();
              },
              child: const Text('Turn off'),
            )
          else if (on)
            TextButton(onPressed: () => widget.wallpaper!.open(), child: const Text('Change'))
          else
            FilledButton(
              onPressed: () async {
                await widget.wallpaper!.open();
                _checkWallpaper();
              },
              child: const Text('Set as wallpaper'),
            ),
        ]),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return ListenableBuilder(
      listenable: widget.store,
      builder: (context, _) {
        final store = widget.store;
        final s = store.settings;
        final pal = paletteById(s.paletteId);
        final stats = computeStats(s, widget.today, store.progressOf);
        final painter = HeatmapPainter(
          settings: s,
          palette: pal,
          today: widget.today,
          progressOf: store.progressOf,
          layout: s.layout,
          revision: store.revision,
        );

        final preview = Column(children: [
          SegmentedButton<bool>(
            segments: const [
              ButtonSegment(value: true, icon: Icon(Icons.smartphone), label: Text('Phone')),
              ButtonSegment(value: false, icon: Icon(Icons.laptop), label: Text('Laptop')),
            ],
            selected: {phone},
            onSelectionChanged: (v) => setState(() => phone = v.first),
          ),
          const SizedBox(height: 16),
          Center(
            child: ConstrainedBox(
              constraints: BoxConstraints(maxHeight: phone ? 560 : 340, maxWidth: 640),
              child: AspectRatio(
                aspectRatio: phone ? 1080 / 2400 : 16 / 9,
                child: Container(
                  padding: EdgeInsets.all(phone ? 6 : 4),
                  decoration: BoxDecoration(
                    color: scheme.outlineVariant,
                    borderRadius: BorderRadius.circular(phone ? 30 : 12),
                  ),
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(phone ? 24 : 8),
                    child: CustomPaint(painter: painter, child: const SizedBox.expand()),
                  ),
                ),
              ),
            ),
          ),
          const SizedBox(height: 12),
          _Legend(palette: pal),
        ]);

        final statCards = Wrap(
          spacing: 12,
          runSpacing: 12,
          children: [
            _Stat(icon: Icons.local_fire_department_rounded, label: 'Current streak', value: '${stats.currentStreak} days'),
            _Stat(icon: Icons.emoji_events_outlined, label: 'Best streak', value: '${stats.bestStreak} days'),
            _Stat(icon: Icons.check_circle_outline, label: 'Productive days', value: '${stats.productiveDays}'),
            _Stat(icon: Icons.percent, label: 'Avg completion', value: '${(stats.averageCompletion * 100).round()}%'),
            _Stat(icon: Icons.flag_outlined, label: 'Day', value: '${stats.dayNumber} of ${stats.totalDays}'),
            _Stat(icon: Icons.hourglass_bottom, label: 'Days left', value: '${stats.daysLeft}'),
          ],
        );

        return SafeArea(
          child: LayoutBuilder(builder: (context, c) {
            final wide = c.maxWidth >= 900;
            final content = wide
                ? Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Expanded(flex: 3, child: preview),
                    const SizedBox(width: 24),
                    Expanded(flex: 2, child: statCards),
                  ])
                : Column(children: [preview, const SizedBox(height: 24), statCards]);
            return SingleChildScrollView(
              padding: const EdgeInsets.all(20),
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text('Your heatmap', style: Theme.of(context).textTheme.headlineSmall),
                const SizedBox(height: 4),
                Text('This is exactly what your wallpaper shows.', style: TextStyle(color: scheme.onSurfaceVariant)),
                const SizedBox(height: 20),
                if (WallpaperBridge.usesWidget)
                  ...[_widgetCard(scheme), const SizedBox(height: 20)]
                else if (wallpaperOn != null)
                  ...[_wallpaperCard(scheme), const SizedBox(height: 20)],
                if (kIsWeb) ...[_saveImageCard(scheme), const SizedBox(height: 20)],
                content,
              ]),
            );
          }),
        );
      },
    );
  }
}

class _Legend extends StatelessWidget {
  const _Legend({required this.palette});

  final Palette palette;

  @override
  Widget build(BuildContext context) {
    final style = TextStyle(fontSize: 12, color: Theme.of(context).colorScheme.onSurfaceVariant);
    Widget sw(Color c) => Container(
          width: 14,
          height: 14,
          margin: const EdgeInsets.only(right: 4),
          decoration: BoxDecoration(color: c, borderRadius: BorderRadius.circular(4), border: Border.all(color: Colors.black12)),
        );
    return Wrap(
      alignment: WrapAlignment.center,
      spacing: 16,
      runSpacing: 6,
      children: [
        Row(mainAxisSize: MainAxisSize.min, children: [sw(palette.future), Text('Ahead', style: style)]),
        Row(mainAxisSize: MainAxisSize.min, children: [sw(palette.missed), Text('Missed', style: style)]),
        Row(mainAxisSize: MainAxisSize.min, children: [
          Text('Less ', style: style),
          for (final c in palette.shades) sw(c),
          Text('More', style: style),
        ]),
      ],
    );
  }
}

class _Stat extends StatelessWidget {
  const _Stat({required this.icon, required this.label, required this.value});

  final IconData icon;
  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return SizedBox(
      width: 168,
      child: Card(
        elevation: 0,
        color: scheme.surfaceContainerHigh,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Icon(icon, size: 20, color: scheme.primary),
            const SizedBox(height: 8),
            Text(value, style: Theme.of(context).textTheme.titleLarge),
            Text(label, style: TextStyle(fontSize: 12, color: scheme.onSurfaceVariant)),
          ]),
        ),
      ),
    );
  }
}
