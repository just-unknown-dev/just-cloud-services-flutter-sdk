/// Where a game keeps its player's session between starts.
library;

import 'package:flutter/foundation.dart';
import 'package:just_storage/just_storage.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'session_folder_web.dart'
    if (dart.library.io) 'session_folder_io.dart'
    as folder;

/// Keeps a few strings on the device. The session token is the only key to
/// an anonymous player, and lets any player back in without asking for a
/// year.
abstract interface class SessionStore {
  Future<String?> read(String key);
  Future<void> write(String key, String value);
  Future<void> delete(String key);
}

/// The store `JustCloudAuthProvider` keeps sessions in unless it's given
/// one: an [EncryptedSessionStore] on Android and iOS, and a
/// [SharedPreferencesSessionStore] everywhere else.
SessionStore defaultSessionStore() =>
    !kIsWeb &&
        (defaultTargetPlatform == TargetPlatform.android ||
            defaultTargetPlatform == TargetPlatform.iOS)
    ? EncryptedSessionStore()
    : SharedPreferencesSessionStore();

/// Phones' default: encrypted with AES-256-GCM by just_storage, in a folder
/// of the SDK's own, `<application support>/just_cloud_services/`, so a
/// game's own `JustStorage.encrypted().clear()` leaves its players signed
/// in. A session an older SDK kept in `shared_preferences` is moved in the
/// first time it's read, so players stay signed in through the update.
///
/// just_storage keeps its key in a file beside the values. The encryption
/// stops anyone reading the token from a copy of the values alone; it
/// doesn't stop anyone who can read the app's whole folder, like a rooted
/// phone. A phone's backup holds both files, so a player who reinstalls the
/// game, or moves to a new phone, is still signed back in.
///
/// When the encrypted file can't be opened or used, sessions are kept in
/// `shared_preferences` instead, so players can still sign in; one kept
/// there is moved back in once the file works again. A file whose key is
/// lost is started over: its sessions are lost with the key.
class EncryptedSessionStore implements SessionStore {
  /// [open] opens a storage that holds sessions only (it's cleared when its
  /// key is lost): by default the SDK's own folder's. [moveFrom] is where
  /// sessions were kept before: by default `shared_preferences`. Both are
  /// for tests.
  EncryptedSessionStore({
    Future<JustKeyValueStorage> Function()? open,
    SessionStore? moveFrom,
  }) : _open = open ?? folder.openSessionStorage,
       _old = moveFrom ?? SharedPreferencesSessionStore();

  final Future<JustKeyValueStorage> Function() _open;
  final SessionStore _old;
  Future<JustKeyValueStorage>? _opening;

  /// Keys whose session [_old] holds no newer copy of, in this run.
  final _moved = <String>{};

  Future<JustKeyValueStorage> get _storage => _opening ??= _open();

  @override
  Future<String?> read(String key) async {
    try {
      final storage = await _storage;
      await _move(storage, key);
      return await storage.read(key);
    } on StorageCorruptException catch (error) {
      _fellBack('read', error);
      await _startOver();
      return _old.read(key);
    } on Exception catch (error) {
      _fellBack('read', error);
      return _old.read(key);
    }
  }

  @override
  Future<void> write(String key, String value) async {
    try {
      await (await _storage).write(key, value);
    } on Exception catch (error) {
      _fellBack('write', error);
      // The newest copy: moved in at the next read.
      _moved.remove(key);
      return _old.write(key, value);
    }
    if (_moved.add(key)) await _old.delete(key);
  }

  @override
  Future<void> delete(String key) async {
    try {
      await (await _storage).delete(key);
    } on Exception catch (error) {
      _fellBack('delete', error);
    }
    await _old.delete(key);
  }

  /// Moves [key]'s session in from [_old], once a run. [_old] has one only
  /// from an older SDK, or from a time the encrypted file failed, so it's
  /// the newest there is.
  Future<void> _move(JustKeyValueStorage storage, String key) async {
    if (_moved.contains(key)) return;
    final old = await _old.read(key);
    if (old != null) {
      await storage.write(key, old);
      await _old.delete(key);
    }
    _moved.add(key);
  }

  Future<void> _startOver() async {
    try {
      await (await _storage).clear();
    } on Exception catch (error) {
      _fellBack('clear', error);
    }
  }

  static void _fellBack(String what, Object error) => debugPrint(
    'EncryptedSessionStore: couldn’t $what the encrypted sessions '
    '(${error.runtimeType}); using shared_preferences.',
  );
}

/// Desktop's and the web's default: `shared_preferences`. On the web, the
/// game's own site's storage, which no other site can read. On a computer,
/// a file in the user's own folder: any program the user runs can read it,
/// encrypted or not.
class SharedPreferencesSessionStore implements SessionStore {
  SharedPreferencesSessionStore([SharedPreferencesAsync? preferences])
    : _preferences = preferences;

  SharedPreferencesAsync? _preferences;
  SharedPreferencesAsync get _prefs =>
      _preferences ??= SharedPreferencesAsync();

  @override
  Future<String?> read(String key) => _prefs.getString(key);

  @override
  Future<void> write(String key, String value) => _prefs.setString(key, value);

  @override
  Future<void> delete(String key) => _prefs.remove(key);
}

/// Kept in memory only: gone when the game closes. For tests, and games
/// that sign in afresh every time.
class MemorySessionStore implements SessionStore {
  final values = <String, String>{};

  @override
  Future<String?> read(String key) async => values[key];

  @override
  Future<void> write(String key, String value) async => values[key] = value;

  @override
  Future<void> delete(String key) async => values.remove(key);
}
