import 'dart:js_interop';
import 'dart:typed_data';

import 'package:web/web.dart' as web;

Future<bool> savePng(Uint8List png, String fileName) async {
  final blob = web.Blob([png.toJS].toJS, web.BlobPropertyBag(type: 'image/png'));
  final file = web.File([png.toJS].toJS, fileName, web.FilePropertyBag(type: 'image/png'));
  final nav = web.window.navigator;
  final data = web.ShareData(files: [file].toJS);
  // iPhone/iPad (and Android Chrome): the share sheet, which has "Save Image".
  try {
    if (nav.canShare(data)) {
      await nav.share(data).toDart;
      return true;
    }
  } catch (e) {
    if ('$e'.contains('AbortError')) return false; // closed the share sheet
  }
  // Everything else: a normal download.
  final url = web.URL.createObjectURL(blob);
  final a = web.HTMLAnchorElement()
    ..href = url
    ..download = fileName;
  web.document.body!.append(a);
  a.click();
  a.remove();
  web.URL.revokeObjectURL(url);
  return true;
}
