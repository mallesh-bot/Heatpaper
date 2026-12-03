import 'package:flutter/material.dart';

import 'src/app.dart';
import 'src/data/store.dart';
import 'src/platform/updater.dart';
import 'src/platform/wallpaper_bridge.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  final store = await AppStore.load();
  runApp(HeatmapApp(store: store, wallpaper: WallpaperBridge(store), updater: Updater()));
}
