import 'package:flutter/material.dart';

import 'src/app.dart';
import 'src/data/store.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  final store = await AppStore.load();
  runApp(HeatmapApp(store: store));
}
