import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import '../platform/updater.dart';

/// "Heatpaper 1.0.1 is ready" dialog with download progress.
Future<void> showUpdateDialog(BuildContext context, Updater updater) {
  return showDialog<void>(
    context: context,
    barrierDismissible: false,
    builder: (ctx) => ListenableBuilder(
      listenable: updater,
      builder: (ctx, _) {
        final u = updater.available;
        final busy = updater.phase == UpdatePhase.downloading || updater.phase == UpdatePhase.installing;
        final text = Theme.of(ctx).textTheme;
        final scheme = Theme.of(ctx).colorScheme;
        final mb = u == null || u.size == 0 ? '' : ' · ${(u.size / 1e6).toStringAsFixed(1)} MB';
        return AlertDialog(
          icon: Icon(Icons.system_update_rounded, color: scheme.primary),
          title: Text(u == null ? 'Update' : 'Heatpaper ${u.version} is ready'),
          content: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text('You have ${updater.currentVersion}$mb', style: text.bodySmall?.copyWith(color: scheme.onSurfaceVariant)),
            if (u != null && u.notes.trim().isNotEmpty) ...[
              const SizedBox(height: 12),
              Text("What's new", style: text.titleSmall),
              const SizedBox(height: 4),
              ConstrainedBox(
                constraints: const BoxConstraints(maxHeight: 200),
                child: SingleChildScrollView(child: Text(u.notes.trim())),
              ),
            ],
            const SizedBox(height: 12),
            Text('Your tasks and settings stay as they are.', style: text.bodySmall?.copyWith(color: scheme.onSurfaceVariant)),
            if (defaultTargetPlatform == TargetPlatform.android) ...[
              const SizedBox(height: 4),
              Text('Update opens your browser to download it. Tap the download to install.', style: text.bodySmall?.copyWith(color: scheme.onSurfaceVariant)),
            ],
            if (updater.phase == UpdatePhase.downloading) ...[
              const SizedBox(height: 16),
              LinearProgressIndicator(value: updater.progress),
              const SizedBox(height: 6),
              Text('Downloading… ${((updater.progress ?? 0) * 100).round()}%', style: text.bodySmall),
            ],
            if (updater.phase == UpdatePhase.installing) ...[
              const SizedBox(height: 16),
              const LinearProgressIndicator(),
              const SizedBox(height: 6),
              Text('Opening installer…', style: text.bodySmall),
            ],
            if (updater.phase == UpdatePhase.failed && updater.error != null) ...[
              const SizedBox(height: 12),
              Text(updater.error!, style: text.bodySmall?.copyWith(color: scheme.error)),
            ],
          ]),
          actions: [
            TextButton(onPressed: busy ? null : () => Navigator.pop(ctx), child: const Text('Later')),
            FilledButton(
              onPressed: busy || u == null ? null : updater.install,
              child: Text(updater.phase == UpdatePhase.failed ? 'Try again' : 'Update'),
            ),
          ],
        );
      },
    ),
  );
}
