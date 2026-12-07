import 'dart:io' show Platform;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../data/store.dart';
import '../heatmap/painter.dart';
import '../heatmap/palette.dart';
import '../links.dart';
import '../models.dart';
import '../platform/desktop.dart';
import '../platform/wallpaper_bridge.dart';
import 'format.dart';
import 'settings_screen.dart' show PaletteChip;
import 'widget_help.dart';

bool get _onPhone => kIsWeb
    ? (defaultTargetPlatform == TargetPlatform.iOS || defaultTargetPlatform == TargetPlatform.android)
    : (Platform.isAndroid || Platform.isIOS);

/// First-run setup: where you use Heatpaper, how long your goal is, how it looks,
/// and turning the wallpaper on. Everything can be changed later in Settings.
class Onboarding extends StatefulWidget {
  const Onboarding({super.key, required this.store, required this.today, this.wallpaper});

  final AppStore store;
  final DateTime today;
  final WallpaperBridge? wallpaper;

  @override
  State<Onboarding> createState() => _OnboardingState();
}

class _OnboardingState extends State<Onboarding> with WidgetsBindingObserver {
  final _pages = PageController();
  int page = 0;
  DeviceUse devices = _onPhone ? DeviceUse.phone : DeviceUse.laptop;
  int? goalDays = 180; // null = custom end date
  late DateTime start = widget.today;
  late DateTime customEnd = addDays(widget.today, 179);
  bool desktopWallpaper = true;
  bool startWithWindows = true;
  bool phoneWallpaperSet = false;

  static const _count = 5;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _pages.dispose();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    // Back from Android's wallpaper preview: was it applied?
    if (state == AppLifecycleState.resumed && _onPhone && WallpaperBridge.isSupported) {
      widget.wallpaper?.isActive().then((on) {
        if (mounted) setState(() => phoneWallpaperSet = on);
      });
    }
  }

  DateTime get end => goalDays == null ? customEnd : addDays(start, goalDays! - 1);

  void _next() {
    if (page == _count - 1) {
      _finish();
      return;
    }
    _pages.nextPage(duration: const Duration(milliseconds: 280), curve: Curves.easeOutCubic);
  }

  void _back() => _pages.previousPage(duration: const Duration(milliseconds: 280), curve: Curves.easeOutCubic);

  Future<void> _finish() async {
    final store = widget.store;
    store.updateSettings((s) {
      s.start = start;
      s.end = end.isBefore(start) ? start : end;
      s.devices = devices;
    });
    if (Desktop.isDesktop) {
      if (desktopWallpaper) await widget.wallpaper?.open();
      await Desktop.setStartAtLogin(startWithWindows);
    }
    store.updateSettings((s) => s.onboarded = true);
  }

  Future<void> _setPhoneWallpaper() async {
    // Setting a wallpaper changes the phone's colour theme, and Android restarts the app.
    // Finish setup first (and save right away) so we don't come back to the welcome page.
    final bridge = widget.wallpaper;
    await _finish();
    await widget.store.save();
    await bridge?.open();
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Scaffold(
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 560),
            child: Column(children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(24, 16, 24, 0),
                child: Row(children: [
                  for (var i = 0; i < _count; i++)
                    Expanded(
                      child: AnimatedContainer(
                        duration: const Duration(milliseconds: 250),
                        height: 4,
                        margin: const EdgeInsets.symmetric(horizontal: 3),
                        decoration: BoxDecoration(
                          color: i <= page ? scheme.primary : scheme.surfaceContainerHighest,
                          borderRadius: BorderRadius.circular(2),
                        ),
                      ),
                    ),
                ]),
              ),
              Expanded(
                child: PageView(
                  controller: _pages,
                  physics: const NeverScrollableScrollPhysics(),
                  onPageChanged: (i) => setState(() => page = i),
                  children: [_welcome(), _devicesPage(), _goalPage(), _lookPage(), _wallpaperPage()],
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(24, 8, 24, 20),
                child: Row(children: [
                  if (page > 0) TextButton(onPressed: _back, child: const Text('Back')),
                  const Spacer(),
                  FilledButton(
                    onPressed: _next,
                    style: FilledButton.styleFrom(minimumSize: const Size(140, 48)),
                    child: Text(switch (page) {
                      0 => 'Get started',
                      const (_count - 1) => 'Start using Heatpaper',
                      _ => 'Next',
                    }),
                  ),
                ]),
              ),
            ]),
          ),
        ),
      ),
    );
  }

  Widget _pageBody({required String title, String? subtitle, required List<Widget> children}) {
    final text = Theme.of(context).textTheme;
    return ListView(padding: const EdgeInsets.fromLTRB(24, 32, 24, 16), children: [
      Text(title, style: text.headlineSmall?.copyWith(fontWeight: FontWeight.w700)),
      if (subtitle != null) ...[
        const SizedBox(height: 8),
        Text(subtitle, style: text.bodyLarge?.copyWith(color: Theme.of(context).colorScheme.onSurfaceVariant)),
      ],
      const SizedBox(height: 24),
      ...children,
    ]);
  }

  Widget _welcome() {
    final text = Theme.of(context).textTheme;
    final scheme = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.all(32),
      child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
        ClipRRect(
          borderRadius: BorderRadius.circular(28),
          child: Image.asset('assets/icon_512.png', width: 112, height: 112),
        ),
        const SizedBox(height: 28),
        Text('Heatpaper', style: text.displaySmall?.copyWith(fontWeight: FontWeight.w800)),
        const SizedBox(height: 12),
        Text(
          'Add the few tasks that matter each day.\nTick them off. Your wallpaper fills in.',
          textAlign: TextAlign.center,
          style: text.titleMedium?.copyWith(color: scheme.onSurfaceVariant, height: 1.4),
        ),
      ]),
    );
  }

  Widget _devicesPage() {
    final other = _onPhone ? 'laptop' : 'phone';
    final otherLink = _onPhone ? releasesPage : androidDownload;
    final needsOther = devices == DeviceUse.both || (_onPhone ? devices == DeviceUse.laptop : devices == DeviceUse.phone);
    return _pageBody(
      title: 'Where do you want your heatmap?',
      subtitle: 'Use it on one device or both. You can change this any time.',
      children: [
        _choice(DeviceUse.phone, Icons.smartphone, 'Phone', 'Live wallpaper on your home and lock screen'),
        _choice(DeviceUse.laptop, Icons.laptop, 'Laptop', 'Desktop wallpaper on Windows or Mac'),
        _choice(DeviceUse.both, Icons.devices, 'Phone and laptop', 'Install Heatpaper on both'),
        if (needsOther) ...[
          const SizedBox(height: 12),
          Card(
            elevation: 0,
            color: Theme.of(context).colorScheme.secondaryContainer,
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text('Get Heatpaper on your $other', style: Theme.of(context).textTheme.titleSmall),
                const SizedBox(height: 6),
                SelectableText(otherLink, style: const TextStyle(fontSize: 13)),
                const SizedBox(height: 6),
                Text(
                  'Each device keeps its own tasks for now. Google sign-in to sync them is coming in an update.',
                  style: Theme.of(context).textTheme.bodySmall,
                ),
                Align(
                  alignment: Alignment.centerRight,
                  child: TextButton.icon(
                    icon: const Icon(Icons.copy, size: 18),
                    label: const Text('Copy link'),
                    onPressed: () {
                      Clipboard.setData(ClipboardData(text: otherLink));
                      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Link copied')));
                    },
                  ),
                ),
              ]),
            ),
          ),
        ],
      ],
    );
  }

  Widget _choice(DeviceUse value, IconData icon, String title, String subtitle) {
    final scheme = Theme.of(context).colorScheme;
    final selected = devices == value;
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Material(
        color: selected ? scheme.primaryContainer : scheme.surfaceContainerLow,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(16),
          side: BorderSide(color: selected ? scheme.primary : Colors.transparent, width: 2),
        ),
        clipBehavior: Clip.antiAlias,
        child: ListTile(
          contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
          leading: Icon(icon, color: selected ? scheme.primary : null),
          title: Text(title, style: const TextStyle(fontWeight: FontWeight.w600)),
          subtitle: Text(subtitle),
          trailing: selected ? Icon(Icons.check_circle, color: scheme.primary) : null,
          onTap: () => setState(() => devices = value),
        ),
      ),
    );
  }

  Widget _goalPage() {
    final days = daysBetween(start, end) + 1;
    Future<void> pickStart() async {
      final d = await showDatePicker(
        context: context,
        initialDate: start,
        firstDate: DateTime(widget.today.year - 1),
        lastDate: DateTime(widget.today.year + 3),
        helpText: 'Goal start date',
      );
      if (d != null) setState(() => start = dateOnly(d));
    }

    Future<void> pickEnd() async {
      final d = await showDatePicker(
        context: context,
        initialDate: end.isBefore(start) ? start : end,
        firstDate: start,
        lastDate: DateTime(widget.today.year + 5),
        helpText: 'Goal end date',
      );
      if (d != null) {
        setState(() {
          goalDays = null;
          customEnd = dateOnly(d);
        });
      }
    }

    return _pageBody(
      title: 'How long is your goal?',
      subtitle: 'Your heatmap covers these days. Pick an exam, a semester, or just the next few months.',
      children: [
        Wrap(spacing: 8, runSpacing: 8, children: [
          for (final (label, n) in [('30 days', 30), ('90 days', 90), ('6 months', 180), ('1 year', 365)])
            ChoiceChip(label: Text(label), selected: goalDays == n, onSelected: (_) => setState(() => goalDays = n)),
          ChoiceChip(label: const Text('Pick an end date'), selected: goalDays == null, onSelected: (_) => pickEnd()),
        ]),
        const SizedBox(height: 24),
        Card(
          elevation: 0,
          color: Theme.of(context).colorScheme.surfaceContainerLow,
          child: Column(children: [
            ListTile(
              leading: const Icon(Icons.flag_outlined),
              title: const Text('Starts'),
              trailing: Text(shortDate(start)),
              onTap: pickStart,
            ),
            ListTile(
              leading: const Icon(Icons.sports_score),
              title: const Text('Ends'),
              trailing: Text(shortDate(end)),
              onTap: pickEnd,
            ),
            ListTile(leading: const Icon(Icons.calendar_month_outlined), title: const Text('Length'), trailing: Text('$days days')),
          ]),
        ),
      ],
    );
  }

  Widget _lookPage() {
    final s = widget.store.settings;
    final preview = Settings(start: start, end: end, paletteId: s.paletteId, layout: s.layout);
    final pal = paletteById(s.paletteId);
    return ListenableBuilder(
      listenable: widget.store,
      builder: (context, _) => _pageBody(
        title: 'Pick a look',
        children: [
          Center(
            child: ConstrainedBox(
              constraints: BoxConstraints(maxHeight: _onPhone ? 300 : 200),
              child: AspectRatio(
                aspectRatio: _onPhone ? 1080 / 2400 : 16 / 9,
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(16),
                  child: CustomPaint(
                    painter: HeatmapPainter(
                      settings: preview,
                      palette: pal,
                      today: widget.today,
                      progressOf: widget.store.progressOf,
                      layout: s.layout,
                      revision: widget.store.revision,
                    ),
                  ),
                ),
              ),
            ),
          ),
          const SizedBox(height: 20),
          Wrap(spacing: 10, runSpacing: 10, alignment: WrapAlignment.center, children: [
            for (final p in palettes)
              PaletteChip(
                palette: p,
                selected: p.id == s.paletteId,
                onTap: () => widget.store.updateSettings((x) => x.paletteId = p.id),
              ),
          ]),
          const SizedBox(height: 20),
          Center(
            child: SegmentedButton<HeatmapLayout>(
              segments: const [
                ButtonSegment(value: HeatmapLayout.months, icon: Icon(Icons.calendar_view_month), label: Text('Months')),
                ButtonSegment(value: HeatmapLayout.grid, icon: Icon(Icons.grid_on), label: Text('Grid')),
              ],
              selected: {s.layout},
              onSelectionChanged: (v) => widget.store.updateSettings((x) => x.layout = v.first),
            ),
          ),
        ],
      ),
    );
  }

  Widget _wallpaperPage() {
    final scheme = Theme.of(context).colorScheme;
    if (Desktop.isDesktop) {
      return _pageBody(
        title: 'Your desktop wallpaper',
        subtitle: 'Heatpaper redraws it when you tick a task and at midnight.',
        children: [
          SwitchListTile(
            value: desktopWallpaper,
            onChanged: (v) => setState(() => desktopWallpaper = v),
            secondary: const Icon(Icons.wallpaper),
            title: const Text('Use the heatmap as my wallpaper'),
            subtitle: const Text('Your current wallpaper comes back if you turn this off.'),
          ),
          SwitchListTile(
            value: startWithWindows,
            onChanged: (v) => setState(() => startWithWindows = v),
            secondary: const Icon(Icons.power_settings_new),
            title: Text(Desktop.isMac ? 'Open at login' : 'Start with Windows'),
            subtitle: Text(Desktop.isMac ? 'Runs quietly in the menu bar so the wallpaper stays current.' : 'Runs quietly in the tray so the wallpaper stays current.'),
          ),
          const SizedBox(height: 12),
          Text(
            Desktop.isMac
                ? 'Closing the window keeps Heatpaper in the menu bar. Click its icon there to quit.'
                : 'Closing the window keeps Heatpaper in the tray (near the clock). Right-click its icon to quit.',
            style: Theme.of(context).textTheme.bodySmall?.copyWith(color: scheme.onSurfaceVariant),
          ),
        ],
      );
    }
    if (kIsWeb) {
      final iphone = defaultTargetPlatform == TargetPlatform.iOS;
      Widget step(IconData icon, String text) => ListTile(leading: Icon(icon), title: Text(text));
      return _pageBody(
        title: 'Almost done',
        subtitle: iphone
            ? "iPhones don't let apps change the wallpaper, so Heatpaper makes you the image instead."
            : 'Heatpaper in your browser makes your wallpaper as an image.',
        children: [
          if (iphone) step(Icons.ios_share, 'Add Heatpaper to your Home Screen: tap Share, then "Add to Home Screen".'),
          step(Icons.wallpaper, 'Heatmap tab → Save image, then set it as your wallpaper from Photos.'),
          step(Icons.cloud_sync_outlined, 'Using Heatpaper on a laptop or Android too? Settings → Sign in with Google keeps them all in sync.'),
        ],
      );
    }
    if (WallpaperBridge.usesWidget) {
      return _pageBody(
        title: 'Add the widget',
        subtitle: "iPhones don't let apps change the wallpaper, so your heatmap lives in a widget. "
            'It updates as you tick tasks.',
        children: [
          if (phoneWallpaperSet)
            Center(child: Chip(avatar: Icon(Icons.check_circle, color: scheme.primary), label: const Text('Widget added'))),
          const WidgetSteps(),
          const SizedBox(height: 8),
          Text(
            'You can do this later too. The Heatmap tab shows these steps again.',
            style: Theme.of(context).textTheme.bodySmall?.copyWith(color: scheme.onSurfaceVariant),
          ),
        ],
      );
    }
    if (!WallpaperBridge.isSupported) {
      return _pageBody(
        title: 'All set',
        subtitle: 'Wallpaper support for this device is coming soon. Your tasks and heatmap work already.',
        children: const [],
      );
    }
    return _pageBody(
      title: 'Make it your wallpaper',
      subtitle: 'It updates by itself as you tick tasks, on your home and lock screen.',
      children: [
        Center(
          child: phoneWallpaperSet
              ? Chip(avatar: Icon(Icons.check_circle, color: scheme.primary), label: const Text('Wallpaper is live'))
              : FilledButton.tonalIcon(
                  icon: const Icon(Icons.wallpaper),
                  label: const Text('Set as wallpaper'),
                  style: FilledButton.styleFrom(minimumSize: const Size(220, 52)),
                  onPressed: _setPhoneWallpaper,
                ),
        ),
        const SizedBox(height: 16),
        Text(
          'On the next screen, tap "Set wallpaper" and choose Home and lock screens. You can also do this later from the Heatmap tab.',
          textAlign: TextAlign.center,
          style: Theme.of(context).textTheme.bodySmall?.copyWith(color: scheme.onSurfaceVariant),
        ),
      ],
    );
  }
}
