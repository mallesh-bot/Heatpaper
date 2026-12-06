import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:heatmap_app/src/sync/token_file.dart';

void main() {
  test('refresh token is stored encrypted and reads back', () async {
    final dir = await Directory.systemTemp.createTemp('hp_token');
    final f = TokenFile('${dir.path}/t.bin');
    expect(await f.read(), isNull);
    await f.write('1//0gSecretRefreshToken-abc_123');
    expect(String.fromCharCodes(await File(f.path).readAsBytes()).contains('SecretRefresh'), isFalse);
    expect(await f.read(), '1//0gSecretRefreshToken-abc_123');
    await f.delete();
    expect(await f.read(), isNull);
    await dir.delete(recursive: true);
  }, skip: !Platform.isWindows);
}
