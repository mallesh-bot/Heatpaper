import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';
import 'package:google_sign_in/google_sign_in.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';

import 'token_file.dart' if (dart.library.js_interop) 'token_file_stub.dart';

/// Heatpaper only asks for its own hidden folder in the user's Google Drive.
const driveScope = 'https://www.googleapis.com/auth/drive.appdata';

/// OAuth clients from the Heatpaper Google Cloud project. Passed at build time with
/// `--dart-define-from-file=%USERPROFILE%\.heatpaper\google.json` (see tools/release.py),
/// so the desktop client secret never lands in the public repo.
class GoogleConfig {
  static const desktopId = String.fromEnvironment('GOOGLE_DESKTOP_CLIENT_ID');
  static const desktopSecret = String.fromEnvironment('GOOGLE_DESKTOP_CLIENT_SECRET');
  static const webId = String.fromEnvironment('GOOGLE_WEB_CLIENT_ID');
  // iPhone also needs its reversed form as a URL scheme in ios/Runner/Info.plist.
  static const iosId = String.fromEnvironment('GOOGLE_IOS_CLIENT_ID');

  static bool get available {
    if (kIsWeb) return webId.isNotEmpty;
    if (Platform.isWindows) return desktopId.isNotEmpty && desktopSecret.isNotEmpty;
    if (Platform.isAndroid) return webId.isNotEmpty;
    if (Platform.isIOS) return iosId.isNotEmpty && webId.isNotEmpty;
    return false;
  }
}

class SignInCancelled implements Exception {
  const SignInCancelled();
  @override
  String toString() => 'Sign-in was cancelled';
}

/// Thrown when the saved sign-in no longer works (access removed, password changed...).
class SignedOutException implements Exception {
  const SignedOutException();
}

/// Web only: Google gives the web app short-lived access (about an hour) and renewing it
/// needs a tap, so sync pauses until the user taps "Sync now".
class ReconnectNeeded implements Exception {
  const ReconnectNeeded();
}

abstract class GoogleAuth {
  GoogleAuth();

  static GoogleAuth? create() {
    if (!GoogleConfig.available) return null;
    if (kIsWeb) return WebGoogleAuth();
    if (Platform.isWindows) return DesktopGoogleAuth();
    if (Platform.isAndroid || Platform.isIOS) return PhoneGoogleAuth();
    return null;
  }

  /// The signed-in account's email, or null when signed out.
  String? get email;

  /// Restores a previous sign-in without showing anything.
  Future<void> restore();

  /// Shows Google's sign-in and asks for Drive app-folder access.
  Future<void> signIn();

  /// A valid access token. Never shows UI; throws [SignedOutException] if sign-in is gone.
  Future<String> accessToken();

  /// Call when Google rejected a token (it may have been revoked early).
  Future<void> tokenRejected(String token);

  /// Gets fresh access, showing Google's popup if needed. Only call from a tap.
  Future<void> reconnect() => accessToken();

  Future<void> signOut();
}

const _emailKey = 'google_email';

// ---------------------------------------------------------------- Windows

/// Google's "installed app" flow: open the browser, catch the answer on a loopback port,
/// keep the refresh token in Windows' protected storage.
class DesktopGoogleAuth extends GoogleAuth {
  final _secure = TokenFile.standard();

  String? _email;
  String? _refresh;
  String? _access;
  DateTime _accessExpires = DateTime(2000);

  @override
  String? get email => _email;

  @override
  Future<void> restore() async {
    _refresh = await _secure.read();
    final prefs = await SharedPreferences.getInstance();
    _email = _refresh == null ? null : prefs.getString(_emailKey);
  }

  static String _random(int n) {
    const chars = 'ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-._~';
    final r = Random.secure();
    return List.generate(n, (_) => chars[r.nextInt(chars.length)]).join();
  }

  @override
  Future<void> signIn() async {
    final verifier = _random(64);
    final challenge = base64Url.encode(sha256.convert(ascii.encode(verifier)).bytes).replaceAll('=', '');
    final state = _random(24);
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    final redirect = 'http://127.0.0.1:${server.port}';
    try {
      final url = Uri.https('accounts.google.com', '/o/oauth2/v2/auth', {
        'client_id': GoogleConfig.desktopId,
        'redirect_uri': redirect,
        'response_type': 'code',
        'scope': 'openid email $driveScope',
        'code_challenge': challenge,
        'code_challenge_method': 'S256',
        'state': state,
        'access_type': 'offline',
        'prompt': 'consent select_account',
      });
      await Process.run('rundll32', ['url.dll,FileProtocolHandler', url.toString()]);

      String? code;
      String? error;
      await for (final req in server.timeout(const Duration(minutes: 10), onTimeout: (s) => s.close())) {
        final q = req.uri.queryParameters;
        if (!q.containsKey('code') && !q.containsKey('error')) {
          req.response.statusCode = 404;
          await req.response.close();
          continue;
        }
        if (q['state'] != state) {
          error = 'state';
        } else {
          code = q['code'];
          error = q['error'];
        }
        req.response.headers.contentType = ContentType.html;
        req.response.write(_page(code != null));
        await req.response.close();
        break;
      }
      if (code == null) {
        if (error == null || error == 'access_denied') throw const SignInCancelled();
        throw Exception('Google sign-in failed ($error)');
      }

      final res = await http.post(Uri.parse('https://oauth2.googleapis.com/token'), body: {
        'code': code,
        'client_id': GoogleConfig.desktopId,
        'client_secret': GoogleConfig.desktopSecret,
        'redirect_uri': redirect,
        'grant_type': 'authorization_code',
        'code_verifier': verifier,
      });
      if (res.statusCode != 200) throw Exception('Google sign-in failed (${res.statusCode})');
      final j = jsonDecode(res.body) as Map<String, dynamic>;
      if (!(j['scope'] as String? ?? '').contains(driveScope)) {
        throw Exception('Heatpaper needs the "Google Drive app data" permission to sync. Please tick it.');
      }
      _refresh = j['refresh_token'] as String?;
      if (_refresh == null) throw Exception('Google did not return a sign-in token');
      _access = j['access_token'] as String?;
      _accessExpires = DateTime.now().add(Duration(seconds: (j['expires_in'] as num? ?? 3600).toInt() - 60));
      _email = _emailFromIdToken(j['id_token'] as String?);
      await _secure.write(_refresh!);
      final prefs = await SharedPreferences.getInstance();
      if (_email != null) await prefs.setString(_emailKey, _email!);
    } finally {
      await server.close(force: true);
    }
  }

  static String? _emailFromIdToken(String? idToken) {
    if (idToken == null) return null;
    try {
      final payload = base64Url.normalize(idToken.split('.')[1]);
      return (jsonDecode(utf8.decode(base64Url.decode(payload))) as Map<String, dynamic>)['email'] as String?;
    } catch (_) {
      return null;
    }
  }

  static String _page(bool ok) => '''<!DOCTYPE html><html><head><meta charset="utf-8"><title>Heatpaper</title>
<style>body{margin:0;height:100vh;display:grid;place-items:center;background:#0f1420;color:#e8ecf5;
font:18px system-ui,sans-serif;text-align:center}p{color:#9aa6bf;font-size:15px}</style></head><body><div>
<h2>${ok ? 'You\'re signed in to Heatpaper' : 'Sign-in didn\'t finish'}</h2>
<p>${ok ? 'You can close this tab. Your tasks will sync in a moment.' : 'You can close this tab and try again from Heatpaper.'}</p>
</div></body></html>''';

  @override
  Future<String> accessToken() async {
    if (_access != null && DateTime.now().isBefore(_accessExpires)) return _access!;
    final refresh = _refresh;
    if (refresh == null) throw const SignedOutException();
    final res = await http.post(Uri.parse('https://oauth2.googleapis.com/token'), body: {
      'client_id': GoogleConfig.desktopId,
      'client_secret': GoogleConfig.desktopSecret,
      'refresh_token': refresh,
      'grant_type': 'refresh_token',
    });
    if (res.statusCode == 400 || res.statusCode == 401) {
      // invalid_grant: access was removed in the Google account, or the token expired.
      await _forget();
      throw const SignedOutException();
    }
    if (res.statusCode != 200) throw HttpException('token refresh ${res.statusCode}');
    final j = jsonDecode(res.body) as Map<String, dynamic>;
    _access = j['access_token'] as String;
    _accessExpires = DateTime.now().add(Duration(seconds: (j['expires_in'] as num? ?? 3600).toInt() - 60));
    return _access!;
  }

  @override
  Future<void> tokenRejected(String token) async {
    if (_access == token) _access = null;
  }

  Future<void> _forget() async {
    _refresh = null;
    _access = null;
    _email = null;
    await _secure.delete();
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove(_emailKey);
  }

  @override
  Future<void> signOut() async {
    final refresh = _refresh;
    await _forget();
    if (refresh != null) {
      try {
        await http.post(Uri.parse('https://oauth2.googleapis.com/revoke'), body: {'token': refresh});
      } catch (_) {}
    }
  }
}

// ---------------------------------------------------------------- Android and iPhone

/// The phone's own Google sign-in (Credential Manager on Android, Google's sheet on
/// iPhone), then a one-time "allow Heatpaper to use its Drive app folder" prompt.
class PhoneGoogleAuth extends GoogleAuth {
  final _gs = GoogleSignIn.instance;
  bool _initialized = false;
  GoogleSignInAccount? _account;
  String? _email;

  @override
  String? get email => _email;

  Future<void> _init() async {
    if (_initialized) return;
    await _gs.initialize(
      clientId: Platform.isIOS ? GoogleConfig.iosId : null,
      serverClientId: GoogleConfig.webId,
    );
    _initialized = true;
  }

  @override
  Future<void> restore() async {
    final prefs = await SharedPreferences.getInstance();
    _email = prefs.getString(_emailKey);
    if (_email == null) return;
    await _init();
    try {
      _account = await _gs.attemptLightweightAuthentication();
    } catch (_) {}
  }

  @override
  Future<void> signIn() async {
    await _init();
    try {
      final account = await _gs.authenticate(scopeHint: const [driveScope]);
      await account.authorizationClient.authorizeScopes(const [driveScope]);
      _account = account;
      _email = account.email;
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(_emailKey, account.email);
    } on GoogleSignInException catch (e) {
      if (e.code == GoogleSignInExceptionCode.canceled) throw const SignInCancelled();
      rethrow;
    }
  }

  @override
  Future<String> accessToken() async {
    if (_email == null) throw const SignedOutException();
    await _init();
    final client = _account?.authorizationClient ?? _gs.authorizationClient;
    final authz = await client.authorizationForScopes(const [driveScope]);
    if (authz == null) {
      throw const SignedOutException();
    }
    return authz.accessToken;
  }

  @override
  Future<void> tokenRejected(String token) async {
    await _init();
    await _gs.authorizationClient.clearAuthorizationToken(accessToken: token);
  }

  @override
  Future<void> signOut() async {
    _email = null;
    _account = null;
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove(_emailKey);
    try {
      await _init();
      await _gs.disconnect();
    } catch (_) {}
  }
}

// ---------------------------------------------------------------- Web (iPhone and any browser)

/// Google Identity Services in the browser. There is no refresh token on the web: access lasts
/// about an hour, and getting more needs a tap (a quick popup that closes itself once you've
/// agreed before).
class WebGoogleAuth extends GoogleAuth {
  final _gs = GoogleSignIn.instance;
  bool _initialized = false;
  String? _email;
  static const _scopes = [driveScope, 'email'];

  @override
  String? get email => _email;

  Future<void> _init() async {
    if (_initialized) return;
    await _gs.initialize(clientId: GoogleConfig.webId);
    _initialized = true;
  }

  @override
  Future<void> restore() async {
    final prefs = await SharedPreferences.getInstance();
    _email = prefs.getString(_emailKey);
    await _init();
  }

  Future<String> _popup() async {
    await _init();
    try {
      final authz = await _gs.authorizationClient.authorizeScopes(_scopes);
      return authz.accessToken;
    } on GoogleSignInException catch (e) {
      final what = '${e.description} ${e.details}';
      if (e.code == GoogleSignInExceptionCode.canceled ||
          e.code == GoogleSignInExceptionCode.interrupted ||
          what.contains('popup_closed')) {
        throw const SignInCancelled();
      }
      if (e.code == GoogleSignInExceptionCode.uiUnavailable || what.contains('popup')) {
        throw Exception("Your browser blocked Google's sign-in window. Allow pop-ups for this page, then try again.");
      }
      throw Exception('Google sign-in failed. Please try again.');
    }
  }

  @override
  Future<void> signIn() async {
    final token = await _popup();
    final res = await http.get(Uri.parse('https://www.googleapis.com/oauth2/v3/userinfo'),
        headers: {'Authorization': 'Bearer $token'});
    _email = res.statusCode == 200 ? (jsonDecode(res.body) as Map<String, dynamic>)['email'] as String? : null;
    _email ??= 'Google account';
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_emailKey, _email!);
  }

  @override
  Future<void> reconnect() => _popup();

  @override
  Future<String> accessToken() async {
    if (_email == null) throw const SignedOutException();
    await _init();
    final authz = await _gs.authorizationClient.authorizationForScopes(_scopes);
    if (authz == null) throw const ReconnectNeeded();
    return authz.accessToken;
  }

  @override
  Future<void> tokenRejected(String token) async {
    await _init();
    await _gs.authorizationClient.clearAuthorizationToken(accessToken: token);
  }

  @override
  Future<void> signOut() async {
    _email = null;
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove(_emailKey);
    try {
      await _init();
      await _gs.signOut();
    } catch (_) {}
  }
}
