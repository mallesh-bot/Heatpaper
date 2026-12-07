import 'package:flutter/material.dart';

/// iPhone: how to add the Heatpaper widget (apps can't place widgets themselves).
class WidgetSteps extends StatelessWidget {
  const WidgetSteps({super.key});

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    Widget step(IconData icon, String s) => ListTile(
          dense: true,
          contentPadding: EdgeInsets.zero,
          leading: Icon(icon),
          title: Text(s),
        );
    return Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
      Text('Home Screen', style: text.titleSmall),
      step(Icons.touch_app_outlined, 'Touch and hold an empty spot until the apps jiggle.'),
      step(Icons.add_box_outlined, 'Tap Edit (or +) at the top left, then Add Widget.'),
      step(Icons.search, 'Search for Heatpaper, pick a size, and tap Add Widget.'),
      const SizedBox(height: 8),
      Text('Lock Screen', style: text.titleSmall),
      step(Icons.lock_outline, 'Touch and hold the Lock Screen, then tap Customize → Lock Screen.'),
      step(Icons.widgets_outlined, 'Tap the widget area under the clock and choose Heatpaper.'),
    ]);
  }
}

Future<void> showWidgetHelp(BuildContext context) => showDialog<void>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Add the Heatpaper widget'),
        content: const SingleChildScrollView(child: WidgetSteps()),
        actions: [TextButton(onPressed: () => Navigator.pop(context), child: const Text('Got it'))],
      ),
    );
