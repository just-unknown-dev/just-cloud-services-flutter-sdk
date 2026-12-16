/// Where a game keeps its player's session between starts.
library;

import 'package:shared_preferences/shared_preferences.dart';

/// Keeps a few strings on the device. The session token is the only key to
/// an anonymous player, and lets any player back in without asking for a
/// year, so a game may want it somewhere safer than the default: give
/// `JustCloudAuthProvider` a store on secure storage.
abstract interface class SessionStore {
  Future<String?> read(String key);
  Future<void> write(String key, String value);
  Future<void> delete(String key);
}

/// The default: `shared_preferences`. On the web, the game's own site's
/// storage, which no other game can read.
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
