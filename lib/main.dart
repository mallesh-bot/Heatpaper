import 'dart:async';

import 'package:flutter/material.dart';

import 'src/app.dart';
import 'src/data/store.dart';
import 'src/platform/desktop.dart';
import 'src/platform/updater.dart';
import 'src/platform/wallpaper_bridge.dart';
import 'src/platform/widget_uploader.dart';
import 'src/sync/sync_service.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  final store = await AppStore.load();
  final sync = SyncService.create(store);
  runApp(HeatmapApp(
    store: store,
    wallpaper: WallpaperBridge(store),
    updater: Updater(),
    sync: sync,
    phoneWidget: WidgetUploader(store),
  ));
  unawaited(Desktop.restoreStartAtLogin(onboarded: store.settings.onboarded));
  await sync?.start();
}
