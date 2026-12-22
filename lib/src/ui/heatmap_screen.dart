import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import '../data/store.dart';
import '../heatmap/logic.dart';
import '../heatmap/painter.dart';
import '../heatmap/palette.dart';
import '../platform/save_image/save_image.dart';
import '../platform/wallpaper_bridge.dart';
import '../platform/widget_uploader.dart';
import 'iphone_widget.dart';
import 'notebook.dart';

class HeatmapScreen extends StatefulWidget {
  const HeatmapScreen({super.key, required this.store, required this.today, this.wallpaper, this.phoneWidget});

  final AppStore store;
  final DateTime today;
  final WallpaperBridge? wallpaper;
  final WidgetUploader? phoneWidget;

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
        palette: st.palette,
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

  /// iPhone web app: a Home Screen widget through the free Scriptable app.
  Widget _phoneWidgetCard(ColorScheme scheme) {
    final on = widget.phoneWidget!.isOn;
    final fg = on ? scheme.onSecondaryContainer : scheme.onPrimaryContainer;
    return Card(
      elevation: 0,
      margin: EdgeInsets.zero,
      color: on ? scheme.secondaryContainer : scheme.primaryContainer,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Row(children: [
          Icon(on ? Icons.check_circle : Icons.widgets_outlined, color: fg),
          const SizedBox(width: 12),
          Expanded(
            child: Text(
              on ? 'Your widget is on. It updates by itself.' : 'Put your heatmap on your Home Screen as a widget. Free.',
              style: TextStyle(color: fg),
            ),
          ),
          const SizedBox(width: 8),
          FilledButton(
            onPressed: () => showIphoneWidgetSetup(context, widget.phoneWidget!),
            child: Text(on ? 'Help' : 'Set up'),
          ),
        ]),
      ),
    );
  }

  Widget _saveImageCard(ColorScheme scheme) {
    final iphone = defaultTargetPlatform == TargetPlatform.iOS;
    return Card(
      elevation: 0,
      margin: EdgeInsets.zero,
      color: scheme.primaryContainer,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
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

  Widget _wallpaperCard(ColorScheme scheme) {
    final on = wallpaperOn == true;
    return Card(
      elevation: 0,
      margin: EdgeInsets.zero,
      color: on ? scheme.secondaryContainer : scheme.primaryContainer,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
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
        final pal = s.palette;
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

        final ledger = Column(children: [
          _Stat(label: 'Current streak', value: '${stats.currentStreak} days'),
          _Stat(label: 'Best streak', value: '${stats.bestStreak} days'),
          _Stat(label: 'Productive days', value: '${stats.productiveDays}'),
          _Stat(label: 'Average completion', value: '${(stats.averageCompletion * 100).round()}%'),
          _Stat(label: 'Day', value: '${stats.dayNumber} of ${stats.totalDays}'),
          _Stat(label: 'Days left', value: '${stats.daysLeft}'),
        ]);

        return LayoutBuilder(builder: (context, c) {
          final wide = c.maxWidth >= 900;
          const inset = EdgeInsets.fromLTRB(textStart, 0, 16, 0);
          final cards = [
            if (wallpaperOn != null) _wallpaperCard(scheme),
            if (isIphoneWeb && widget.phoneWidget != null) _phoneWidgetCard(scheme),
            if (kIsWeb) _saveImageCard(scheme),
          ];
          return NotebookPage(
            maxWidth: wide ? 1040 : 640,
            child: SingleChildScrollView(
              padding: const EdgeInsets.only(bottom: 24),
              child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                const PageTitle('Heatmap', subtitle: 'This is exactly what your wallpaper shows.'),
                for (final card in cards) Padding(padding: inset.copyWith(bottom: 16), child: card),
                const SizedBox(height: 4),
                if (wide)
                  Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Expanded(flex: 3, child: Padding(padding: inset, child: preview)),
                    Expanded(flex: 2, child: ledger),
                  ])
                else ...[
                  Padding(padding: inset, child: preview),
                  const SizedBox(height: 20),
                  Divider(color: scheme.outlineVariant),
                  ledger,
                ],
              ]),
            ),
          );
        });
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
  const _Stat({required this.label, required this.value});

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) => RuledRow(
        child: Padding(
          padding: const EdgeInsets.only(right: 20),
          child: Row(children: [
            Expanded(child: Text(label, style: TextStyle(color: Theme.of(context).colorScheme.onSurfaceVariant))),
            Text(value, style: Theme.of(context).textTheme.titleLarge),
          ]),
        ),
      );
}
