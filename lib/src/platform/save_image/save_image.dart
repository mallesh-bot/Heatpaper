import 'dart:typed_data';

import 'save_image_stub.dart' if (dart.library.js_interop) 'save_image_web.dart' as impl;

/// Web: hands a PNG to the browser. On iPhone this opens the share sheet ("Save Image"
/// puts it in Photos); elsewhere it downloads the file. Returns false if nothing happened.
Future<bool> savePng(Uint8List png, String fileName) => impl.savePng(png, fileName);
