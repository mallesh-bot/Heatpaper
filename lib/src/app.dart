import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'data/store.dart';
import 'models.dart';
import 'platform/updater.dart';
import 'platform/wallpaper_bridge.dart';
import 'platform/widget_uploader.dart';
import 'sync/sync_service.dart';
import 'ui/heatmap_screen.dart';
import 'ui/settings_screen.dart';
import 'ui/notebook.dart';
import 'ui/notes_screen.dart';
import 'ui/onboarding.dart';
import 'ui/today_screen.dart';
import 'ui/update_dialog.dart';

const appName = 'Heatpaper';

class HeatmapApp extends StatelessWidget {
  const HeatmapApp({super.key, required this.store, this.wallpaper, this.updater, this.sync, this.phoneWidget});

  final AppStore store;
  final WallpaperBridge? wallpaper;
  final Updater? updater;
  final SyncService? sync;
  final WidgetUploader? phoneWidget;

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: store,
      builder: (context, _) {
        final palette = store.settings.palette;
        return MaterialApp(
          title: appName,
          debugShowCheckedModeBanner: false,
          theme: notebookTheme(palette, Brightness.light),
          darkTheme: notebookTheme(palette, Brightness.dark),
          home: store.settings.onboarded
              ? HomeShell(store: store, wallpaper: wallpaper, updater: updater, sync: sync, phoneWidget: phoneWidget)
              : Onboarding(store: store, today: dateOnly(DateTime.now()), wallpaper: wallpaper),
        );
      },
    );
  }
}

/// Holds "today" and refreshes it after midnight so the UI and wallpaper roll over.
class Clock extends ChangeNotifier {
  Clock() {
    _schedule();
  }

  DateTime today = dateOnly(DateTime.now());
  Timer? _timer;

  void _schedule() {
    final now = DateTime.now();
    final next = DateTime(now.year, now.month, now.day + 1, 0, 0, 5);
    _timer = Timer(next.difference(now), () {
      today = dateOnly(DateTime.now());
      notifyListeners();
      _schedule();
    });
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }
}

class HomeShell extends StatefulWidget {
  const HomeShell({super.key, required this.store, this.wallpaper, this.updater, this.sync, this.phoneWidget});

  final AppStore store;
  final WallpaperBridge? wallpaper;
  final Updater? updater;
  final SyncService? sync;
  final WidgetUploader? phoneWidget;

  @override
  State<HomeShell> createState() => _HomeShellState();
}

class _HomeShellState extends State<HomeShell> with WidgetsBindingObserver {
  final clock = Clock();
  int index = 0;
  bool _updatePrompted = false;
  bool _webTabTaken = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _checkForUpdate();
      _openFromWidget();
    });
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      _checkForUpdate();
      _openFromWidget();
    }
  }

  /// A tap on a Home Screen widget says which screen to show.
  Future<void> _openFromWidget() async {
    String? tab;
    if (kIsWeb) {
      // iPhone notes widget links to /app/?tab=notes
      if (!_webTabTaken && Uri.base.queryParameters['tab'] == 'notes') setState(() => index = 1);
      _webTabTaken = true;
      return;
    }
    try {
      tab = await const MethodChannel('heatpaper/widgets').invokeMethod<String>('takeLaunchTab');
    } on MissingPluginException {
      return; // not Android
    }
    if (tab == null || !mounted) return;
    setState(() => index = tab == 'today' ? 0 : 1);
    if (tab == 'new_note') {
      Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => NoteEditor(store: widget.store)));
    }
  }

  /// Quietly checks (at most every 6 h) and offers the update once per app run.
  Future<void> _checkForUpdate() async {
    final u = widget.updater;
    if (u == null || _updatePrompted) return;
    final found = await u.check();
    if (found == null || !mounted || _updatePrompted) return;
    _updatePrompted = true;
    await showUpdateDialog(context, u);
  }

  static const _destinations = [
    (icon: Icons.check_circle_outline, selected: Icons.check_circle, label: 'Today'),
    (icon: Icons.sticky_note_2_outlined, selected: Icons.sticky_note_2, label: 'Notes'),
    (icon: Icons.grid_view_outlined, selected: Icons.grid_view_rounded, label: 'Heatmap'),
    (icon: Icons.tune_outlined, selected: Icons.tune, label: 'Settings'),
  ];

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    clock.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: clock,
      builder: (context, _) {
        final pages = [
          TodayScreen(store: widget.store, today: clock.today),
          NotesScreen(store: widget.store),
          HeatmapScreen(store: widget.store, today: clock.today, wallpaper: widget.wallpaper, phoneWidget: widget.phoneWidget),
          SettingsScreen(
            store: widget.store,
            today: clock.today,
            updater: widget.updater,
            wallpaper: widget.wallpaper,
            sync: widget.sync,
            phoneWidget: widget.phoneWidget,
          ),
        ];
        final wide = MediaQuery.sizeOf(context).width >= 720;
        if (wide) {
          return Scaffold(
            body: Row(children: [
              NavigationRail(
                selectedIndex: index,
                onDestinationSelected: (i) => setState(() => index = i),
                labelType: NavigationRailLabelType.all,
                leading: Padding(
                  padding: const EdgeInsets.symmetric(vertical: 16),
                  child: Icon(Icons.grid_on_rounded, color: Theme.of(context).colorScheme.primary, size: 28),
                ),
                destinations: [
                  for (final d in _destinations)
                    NavigationRailDestination(icon: Icon(d.icon), selectedIcon: Icon(d.selected), label: Text(d.label)),
                ],
              ),
              const VerticalDivider(width: 1),
              Expanded(child: pages[index]),
            ]),
          );
        }
        return Scaffold(
          body: pages[index],
          bottomNavigationBar: DecoratedBox(
            position: DecorationPosition.foreground,
            decoration: BoxDecoration(border: Border(top: BorderSide(color: Theme.of(context).colorScheme.outlineVariant))),
            child: NavigationBar(
              selectedIndex: index,
              onDestinationSelected: (i) => setState(() => index = i),
              destinations: [
                for (final d in _destinations)
                  NavigationDestination(icon: Icon(d.icon), selectedIcon: Icon(d.selected), label: d.label),
              ],
            ),
          ),
        );
      },
    );
  }
}
