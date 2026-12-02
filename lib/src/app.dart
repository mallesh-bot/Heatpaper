import 'dart:async';

import 'package:flutter/material.dart';

import 'data/store.dart';
import 'heatmap/palette.dart';
import 'models.dart';
import 'platform/wallpaper_bridge.dart';
import 'ui/heatmap_screen.dart';
import 'ui/settings_screen.dart';
import 'ui/today_screen.dart';

const appName = 'Heatmap';

class HeatmapApp extends StatelessWidget {
  const HeatmapApp({super.key, required this.store, this.wallpaper});

  final AppStore store;
  final WallpaperBridge? wallpaper;

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: store,
      builder: (context, _) {
        final accent = paletteById(store.settings.paletteId).accent;
        ThemeData theme(Brightness b) => ThemeData(
              useMaterial3: true,
              colorScheme: ColorScheme.fromSeed(seedColor: accent, brightness: b),
              visualDensity: VisualDensity.standard,
            );
        return MaterialApp(
          title: appName,
          debugShowCheckedModeBanner: false,
          theme: theme(Brightness.light),
          darkTheme: theme(Brightness.dark),
          home: HomeShell(store: store, wallpaper: wallpaper),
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
  const HomeShell({super.key, required this.store, this.wallpaper});

  final AppStore store;
  final WallpaperBridge? wallpaper;

  @override
  State<HomeShell> createState() => _HomeShellState();
}

class _HomeShellState extends State<HomeShell> {
  final clock = Clock();
  int index = 0;

  static const _destinations = [
    (icon: Icons.check_circle_outline, selected: Icons.check_circle, label: 'Today'),
    (icon: Icons.grid_view_outlined, selected: Icons.grid_view_rounded, label: 'Heatmap'),
    (icon: Icons.tune_outlined, selected: Icons.tune, label: 'Settings'),
  ];

  @override
  void dispose() {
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
          HeatmapScreen(store: widget.store, today: clock.today, wallpaper: widget.wallpaper),
          SettingsScreen(store: widget.store, today: clock.today),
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
          bottomNavigationBar: NavigationBar(
            selectedIndex: index,
            onDestinationSelected: (i) => setState(() => index = i),
            destinations: [
              for (final d in _destinations)
                NavigationDestination(icon: Icon(d.icon), selectedIcon: Icon(d.selected), label: d.label),
            ],
          ),
        );
      },
    );
  }
}
