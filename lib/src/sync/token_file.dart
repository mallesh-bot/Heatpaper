import 'dart:ffi';
import 'dart:io';
import 'dart:typed_data';

import 'package:ffi/ffi.dart';
import 'package:win32/win32.dart';

/// Keeps one secret (the Google refresh token) in a file encrypted with Windows DPAPI,
/// so only this Windows user account can read it.
class TokenFile {
  TokenFile(this.path);

  /// %LOCALAPPDATA%\Heatpaper\google-token.bin
  factory TokenFile.standard() =>
      TokenFile('${Platform.environment['LOCALAPPDATA']}\\Heatpaper\\google-token.bin');

  final String path;

  Future<String?> read() async {
    final f = File(path);
    if (!await f.exists()) return null;
    try {
      final plain = _unprotect(await f.readAsBytes());
      return String.fromCharCodes(plain);
    } catch (_) {
      return null; // copied from another PC or user: unreadable, treat as signed out
    }
  }

  Future<void> write(String secret) async {
    final f = File(path);
    await f.parent.create(recursive: true);
    await f.writeAsBytes(_protect(Uint8List.fromList(secret.codeUnits)), flush: true);
  }

  Future<void> delete() async {
    final f = File(path);
    if (await f.exists()) await f.delete();
  }

  static Uint8List _protect(Uint8List data) => _run(data, encrypt: true);
  static Uint8List _unprotect(Uint8List data) => _run(data, encrypt: false);

  static Uint8List _run(Uint8List data, {required bool encrypt}) {
    final inBlob = calloc<CRYPT_INTEGER_BLOB>();
    final outBlob = calloc<CRYPT_INTEGER_BLOB>();
    final buf = calloc<Uint8>(data.isEmpty ? 1 : data.length);
    try {
      buf.asTypedList(data.length).setAll(0, data);
      inBlob.ref
        ..cbData = data.length
        ..pbData = buf;
      const uiForbidden = 0x1; // CRYPTPROTECT_UI_FORBIDDEN
      final ok = encrypt
          ? CryptProtectData(inBlob, nullptr, nullptr, nullptr, nullptr, uiForbidden, outBlob)
          : CryptUnprotectData(inBlob, nullptr, nullptr, nullptr, nullptr, uiForbidden, outBlob);
      if (ok == 0) throw WindowsException(GetLastError());
      final result = Uint8List.fromList(outBlob.ref.pbData.asTypedList(outBlob.ref.cbData));
      LocalFree(outBlob.ref.pbData);
      return result;
    } finally {
      calloc.free(buf);
      calloc.free(inBlob);
      calloc.free(outBlob);
    }
  }
}
