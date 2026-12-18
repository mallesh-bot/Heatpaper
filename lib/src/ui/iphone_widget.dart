import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import '../platform/open_link/open_link.dart';
import '../platform/widget_uploader.dart';

/// The web app running on an iPhone or iPad.
bool get isIphoneWeb => kIsWeb && defaultTargetPlatform == TargetPlatform.iOS;

/// Step-by-step setup for the free Scriptable widget.
Future<void> showIphoneWidgetSetup(BuildContext context, WidgetUploader uploader) {
  uploader.preload();
  return showDialog<void>(context: context, builder: (_) => _SetupDialog(uploader: uploader));
}

class _SetupDialog extends StatefulWidget {
  const _SetupDialog({required this.uploader});

  final WidgetUploader uploader;

  @override
  State<_SetupDialog> createState() => _SetupDialogState();
}

class _SetupDialogState extends State<_SetupDialog> {
  bool copied = false;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final scheme = Theme.of(context).colorScheme;
    Widget step(int n, String s, [Widget? action]) => Padding(
          padding: const EdgeInsets.only(bottom: 12),
          child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            CircleAvatar(radius: 12, child: Text('$n', style: const TextStyle(fontSize: 12))),
            const SizedBox(width: 12),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(s),
                if (action != null) Padding(padding: const EdgeInsets.only(top: 6), child: action),
              ]),
            ),
          ]),
        );
    if (!isIphoneWeb) {
      return AlertDialog(
        title: const Text('iPhone widget'),
        content: const Text(
          'Open Heatpaper on your iPhone (heatpaper.pages.dev/app) and set up the widget from the Heatmap tab.\n\n'
          'When this device is signed in to the same Google account, it keeps the widget up to date too.',
        ),
        actions: [TextButton(onPressed: () => Navigator.pop(context), child: const Text('OK'))],
      );
    }
    return AlertDialog(
      title: const Text('Add a Heatpaper widget'),
      content: SingleChildScrollView(
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
          Text(
            'iPhones only allow widgets from apps, so Heatpaper uses Scriptable, a free app made for custom widgets.',
            style: text.bodyMedium?.copyWith(color: scheme.onSurfaceVariant),
          ),
          const SizedBox(height: 16),
          step(1, 'Get Scriptable from the App Store (free).',
              OutlinedButton.icon(
                icon: const Icon(Icons.open_in_new, size: 18),
                label: const Text('Open App Store'),
                onPressed: () => openLink(WidgetUploader.scriptablePage),
              )),
          step(2, 'Copy your widget.',
              FilledButton.icon(
                icon: Icon(copied ? Icons.check : Icons.copy, size: 18),
                label: Text(copied ? 'Copied' : 'Copy widget'),
                onPressed: () {
                  final ok = widget.uploader.copyScript(); // straight from the tap: Safari requires it
                  setState(() => copied = ok);
                  if (!ok) {
                    ScaffoldMessenger.of(context)
                        .showSnackBar(const SnackBar(content: Text('One moment, then tap Copy widget again.')));
                  }
                },
              )),
          step(3, 'Open Scriptable, tap +, tap the empty page and choose Paste. Then tap Done. You only do this once: the widget updates itself, and no Shortcut is needed.'),
          step(4, 'Home Screen: touch and hold an empty spot, tap Edit → Add Widget → Scriptable, pick a size and tap Add Widget.'),
          step(5, 'While the apps jiggle, tap the new widget, then Script → choose the script you pasted.'),
          step(6, 'Notes widget: add a second Scriptable widget the same way, choose the same script, and type notes in Parameter.'),
          Text(
            'Lock Screen: touch and hold it, tap Customize → Lock Screen, tap the widget area and choose Scriptable, then pick the script the same way.',
            style: text.bodySmall?.copyWith(color: scheme.onSurfaceVariant),
          ),
          const SizedBox(height: 8),
          Text(
            'The tracker shows which days you were productive and today\'s count, never your tasks. '
            'The notes widget needs "Show notes on the widget" turned on in Settings. Widgets update every few minutes.',
            style: text.bodySmall?.copyWith(color: scheme.onSurfaceVariant),
          ),
        ]),
      ),
      actions: [TextButton(onPressed: () => Navigator.pop(context), child: const Text('Done'))],
    );
  }
}

/// Settings card: shows whether the widget is on, lets you set it up or turn it off.
class IphoneWidgetSection extends StatelessWidget {
  const IphoneWidgetSection({super.key, required this.uploader, required this.card});

  final WidgetUploader uploader;

  /// Wraps the content in the settings screen's section style.
  final Widget Function(String title, List<Widget> children) card;

  Future<void> _confirmOff(BuildContext context) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Turn off the iPhone widget?'),
        content: const Text(
          "Your heatmap summary is deleted from Heatpaper's site and the widget shows \"Open Heatpaper\". "
          'You can set it up again any time.',
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Cancel')),
          FilledButton(onPressed: () => Navigator.pop(context, true), child: const Text('Turn off')),
        ],
      ),
    );
    if (ok == true) await uploader.turnOff();
  }

  @override
  Widget build(BuildContext context) {
    final on = uploader.isOn;
    return card('iPhone widget', [
      ListTile(
        leading: Icon(on ? Icons.check_circle_outline : Icons.widgets_outlined),
        title: Text(on ? 'On' : 'Your heatmap on an iPhone Home Screen'),
        subtitle: Text(on
            ? 'Every device signed in to your Google account keeps it up to date.'
            : 'Free, with the Scriptable app. ${isIphoneWeb ? 'Takes about a minute.' : 'Set it up on your iPhone.'}'),
      ),
      if (on)
        SwitchListTile(
          secondary: const Icon(Icons.sticky_note_2_outlined),
          title: const Text('Show notes on the widget'),
          subtitle: const Text("Copies your newest note titles to Heatpaper's site for the notes widget. Off: notes stay on your devices."),
          value: uploader.store.settings.widgetNotes,
          onChanged: (v) => uploader.store.updateSettings((s) => s.widgetNotes = v),
        ),
      Padding(
        padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
        child: Wrap(spacing: 8, children: [
          if (!on || isIphoneWeb)
            FilledButton.tonal(
              onPressed: () => showIphoneWidgetSetup(context, uploader),
              child: Text(on ? 'Set up again' : 'Set up'),
            ),
          if (on) TextButton(onPressed: () => _confirmOff(context), child: const Text('Turn off')),
        ]),
      ),
    ]);
  }
}
