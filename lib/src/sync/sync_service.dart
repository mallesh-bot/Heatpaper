import 'dart:async';
import 'dart:io';

import 'package:flutter/widgets.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';

import '../data/store.dart';
import 'drive.dart';
import 'google_auth.dart';

enum SyncState { signedOut, signingIn, syncing, synced, offline, error, paused }

/// Keeps this device's tasks in step with the copy in the user's Google Drive app folder.
///
/// Each sync: download the Drive copy if it changed, merge it in (later change wins per task),
/// and upload the result if Drive is missing anything. Runs after local edits (a few seconds
/// later), every couple of minutes, and when the app comes back to the foreground.
class SyncService extends ChangeNotifier with WidgetsBindingObserver {
  SyncService(this.store, this.auth) : drive = DriveAppData(auth);

  /// Null when this build has no Google sign-in (tests, unsupported platforms).
  static SyncService? create(AppStore store) {
    final auth = GoogleAuth.create();
    return auth == null ? null : SyncService(store, auth);
  }

  final AppStore store;
  final GoogleAuth auth;
  final DriveAppData drive;

  SyncState state = SyncState.signedOut;
  DateTime? lastSynced;
  String? error;
  String? get email => auth.email;
  bool get signedIn => auth.email != null;

  static const _debounce = Duration(seconds: 3);
  static const _every = Duration(minutes: 2);
  static const _lastSyncedKey = 'google_last_synced';

  DriveFile? _file;
  bool _running = false;
  bool _again = false;
  Timer? _soon;
  Timer? _periodic;

  Future<void> start() async {
    WidgetsBinding.instance.addObserver(this);
    store.localEdits.addListener(_onLocalEdit);
    await auth.restore();
    final prefs = await SharedPreferences.getInstance();
    final ms = prefs.getInt(_lastSyncedKey);
    if (ms != null) lastSynced = DateTime.fromMillisecondsSinceEpoch(ms);
    if (signedIn) {
      _set(SyncState.synced);
      _startTimers();
      unawaited(syncNow());
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed && signedIn) unawaited(syncNow());
  }

  void _onLocalEdit() {
    if (!signedIn) return;
    _soon?.cancel();
    _soon = Timer(_debounce, syncNow);
  }

  void _startTimers() {
    _periodic?.cancel();
    _periodic = Timer.periodic(_every, (_) => syncNow());
  }

  void _set(SyncState s, [String? err]) {
    state = s;
    error = err;
    notifyListeners();
  }

  /// Shows Google's sign-in, then syncs straight away (combining this device's tasks with the Drive copy).
  Future<void> signIn() async {
    _set(SyncState.signingIn);
    try {
      await auth.signIn();
    } on SignInCancelled {
      _set(SyncState.signedOut);
      return;
    } catch (e) {
      _set(SyncState.signedOut, _friendly(e));
      return;
    }
    _file = null;
    _startTimers();
    await syncNow();
  }

  Future<void> signOut() async {
    _periodic?.cancel();
    _soon?.cancel();
    _file = null;
    await auth.signOut();
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove(_lastSyncedKey);
    lastSynced = null;
    _set(SyncState.signedOut);
  }

  /// From a "Sync now" tap: on the web this may first show Google's quick popup to renew access.
  Future<void> syncFromTap() async {
    if (state == SyncState.paused) {
      try {
        await auth.reconnect();
      } on SignInCancelled {
        return;
      } catch (e) {
        _set(SyncState.paused, _friendly(e));
        return;
      }
    }
    await syncNow();
  }

  Future<void> syncNow() async {
    if (!signedIn) return;
    if (_running) {
      _again = true;
      return;
    }
    _running = true;
    _set(SyncState.syncing);
    try {
      do {
        _again = false;
        await _syncOnce();
      } while (_again);
      lastSynced = DateTime.now();
      final prefs = await SharedPreferences.getInstance();
      await prefs.setInt(_lastSyncedKey, lastSynced!.millisecondsSinceEpoch);
      _set(SyncState.synced);
    } on ReconnectNeeded {
      _set(SyncState.paused);
    } on SignedOutException {
      _periodic?.cancel();
      await auth.signOut();
      _set(SyncState.signedOut, 'Your Google sign-in expired. Sign in again to keep syncing.');
    } on SocketException {
      _set(SyncState.offline);
    } on http.ClientException {
      _set(SyncState.offline);
    } catch (e) {
      debugPrint('sync failed: $e');
      _set(SyncState.error, _friendly(e));
    } finally {
      _running = false;
    }
  }

  Future<void> _syncOnce() async {
    final found = await drive.find();
    var needUpload = found == null;
    if (found != null && found.version != _file?.version) {
      final remote = await drive.read(found);
      store.merge(remote);
      // Upload only if the Drive copy is missing something this device has.
      final scratch = AppStore.scratch();
      scratch.merge(remote);
      needUpload = scratch.merge(store.toSyncJson());
    } else if (found != null) {
      needUpload = _uploadedEdits != store.localEdits.value;
    }
    _file = found;
    if (needUpload) {
      final edits = store.localEdits.value;
      _file = await drive.write(found, store.toSyncJson());
      _uploadedEdits = edits;
    } else {
      _uploadedEdits = store.localEdits.value;
    }
  }

  int _uploadedEdits = -1;

  static String _friendly(Object e) {
    if (e is DriveException && e.status == 403) {
      return 'Google Drive refused access. Try signing out and in again.';
    }
    final s = e.toString();
    return s.startsWith('Exception: ') ? s.substring(11) : s;
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    store.localEdits.removeListener(_onLocalEdit);
    _soon?.cancel();
    _periodic?.cancel();
    super.dispose();
  }
}
