import 'dart:convert';
import 'dart:io';

import 'package:http/http.dart' as http;

import 'google_auth.dart';

/// The one file Heatpaper keeps in the user's hidden Drive app folder.
class DriveFile {
  DriveFile(this.id, this.version);
  final String id;
  final String version;
}

class DriveException implements Exception {
  DriveException(this.status, this.body);
  final int status;
  final String body;
  @override
  String toString() => 'Google Drive error $status';
}

/// Just enough of the Drive v3 REST API: find, read and write one JSON file in appDataFolder.
class DriveAppData {
  DriveAppData(this.auth, {http.Client? client}) : _http = client ?? http.Client();

  static const fileName = 'heatpaper-sync.json';
  final GoogleAuth auth;
  final http.Client _http;

  Future<http.Response> _send(Future<http.Response> Function(Map<String, String> headers) call) async {
    for (var attempt = 0; ; attempt++) {
      final token = await auth.accessToken();
      final res = await call({'Authorization': 'Bearer $token'});
      if (res.statusCode == 401 && attempt == 0) {
        await auth.tokenRejected(token); // expired early; get a fresh one and retry once
        continue;
      }
      if (res.statusCode == 401) throw const SignedOutException();
      if (res.statusCode >= 300) throw DriveException(res.statusCode, res.body);
      return res;
    }
  }

  Future<DriveFile?> find() async {
    final url = Uri.https('www.googleapis.com', '/drive/v3/files', {
      'spaces': 'appDataFolder',
      'q': "name = '$fileName' and trashed = false",
      'fields': 'files(id,version)',
      'orderBy': 'modifiedTime desc',
      'pageSize': '10',
    });
    final res = await _send((h) => _http.get(url, headers: h));
    final files = (jsonDecode(res.body)['files'] as List).cast<Map<String, dynamic>>();
    if (files.isEmpty) return null;
    return DriveFile(files.first['id'] as String, '${files.first['version']}');
  }

  Future<Map<String, dynamic>> read(DriveFile f) async {
    final url = Uri.https('www.googleapis.com', '/drive/v3/files/${f.id}', {'alt': 'media'});
    final res = await _send((h) => _http.get(url, headers: h));
    return jsonDecode(utf8.decode(res.bodyBytes)) as Map<String, dynamic>;
  }

  /// Creates the file (when [existing] is null) or replaces its contents. Returns the new version.
  Future<DriveFile> write(DriveFile? existing, Map<String, dynamic> data) async {
    final body = utf8.encode(jsonEncode(data));
    if (existing != null) {
      final url = Uri.https('www.googleapis.com', '/upload/drive/v3/files/${existing.id}',
          {'uploadType': 'media', 'fields': 'id,version'});
      final res = await _send((h) => _http.patch(url, headers: {...h, HttpHeaders.contentTypeHeader: 'application/json'}, body: body));
      final j = jsonDecode(res.body) as Map<String, dynamic>;
      return DriveFile(j['id'] as String, '${j['version']}');
    }
    const boundary = 'heatpaper-boundary-7f3a';
    final meta = jsonEncode({'name': fileName, 'parents': ['appDataFolder'], 'mimeType': 'application/json'});
    final multipart = <int>[
      ...utf8.encode('--$boundary\r\nContent-Type: application/json; charset=UTF-8\r\n\r\n$meta\r\n'),
      ...utf8.encode('--$boundary\r\nContent-Type: application/json\r\n\r\n'),
      ...body,
      ...utf8.encode('\r\n--$boundary--'),
    ];
    final url = Uri.https('www.googleapis.com', '/upload/drive/v3/files', {'uploadType': 'multipart', 'fields': 'id,version'});
    final res = await _send((h) => _http.post(url,
        headers: {...h, HttpHeaders.contentTypeHeader: 'multipart/related; boundary=$boundary'}, body: multipart));
    final j = jsonDecode(res.body) as Map<String, dynamic>;
    return DriveFile(j['id'] as String, '${j['version']}');
  }
}
