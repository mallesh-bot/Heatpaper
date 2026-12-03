import 'package:flutter_test/flutter_test.dart';
import 'package:heatmap_app/src/platform/updater.dart';

void main() {
  final manifest = {
    'version': '1.0.2',
    'build': 3,
    'notes': 'Fixes',
    'android': {
      'arm64-v8a': {'url': 'https://x/arm64.apk', 'sha256': 'ABC', 'size': 100},
      'universal': {'url': 'https://x/all.apk', 'sha256': 'def', 'size': 300},
    },
  };

  test('newer build picks the matching ABI', () {
    final u = pickUpdate(manifest, currentBuild: 2, abis: ['arm64-v8a', 'armeabi-v7a']);
    expect(u!.url, 'https://x/arm64.apk');
    expect(u.sha256, 'abc');
    expect(u.version, '1.0.2');
  });

  test('unknown ABI falls back to universal', () {
    expect(pickUpdate(manifest, currentBuild: 2, abis: ['x86'])!.url, 'https://x/all.apk');
  });

  test('same or older build means no update', () {
    expect(pickUpdate(manifest, currentBuild: 3, abis: ['arm64-v8a']), isNull);
    expect(pickUpdate(manifest, currentBuild: 9, abis: ['arm64-v8a']), isNull);
  });

  test('rejects non-http urls and missing checksums', () {
    final bad = {
      'build': 5,
      'android': {
        'universal': {'url': 'file:///sdcard/evil.apk', 'sha256': 'a'},
      },
    };
    expect(pickUpdate(bad, currentBuild: 1, abis: []), isNull);
    final noSum = {
      'build': 5,
      'android': {
        'universal': {'url': 'https://x/a.apk'},
      },
    };
    expect(pickUpdate(noSum, currentBuild: 1, abis: []), isNull);
  });

  test('windows picks the installer', () {
    final m = {
      ...manifest,
      'windows': {'url': 'https://x/Heatpaper-Setup.exe', 'sha256': 'AA', 'size': 9},
    };
    expect(pickUpdate(m, currentBuild: 2, abis: [], platform: 'windows')!.url, 'https://x/Heatpaper-Setup.exe');
    expect(pickUpdate(manifest, currentBuild: 2, abis: [], platform: 'windows'), isNull);
  });

  test('mac picks the zip', () {
    final m = {
      ...manifest,
      'macos': {'url': 'https://x/Heatpaper-macOS.zip', 'sha256': 'BB', 'size': 9},
    };
    expect(pickUpdate(m, currentBuild: 2, abis: [], platform: 'macos')!.url, 'https://x/Heatpaper-macOS.zip');
  });
}
