/// A player's data in the cloud, their public data, and the game's data
/// (docs/design/cloud-data-leaderboards.md, "Data a game keeps").
library;

import 'dart:math';

import 'package:http/http.dart' as http;

import 'data_api.dart';
import 'just_cloud_auth_provider.dart';

/// A key's value in the cloud, with its version.
class CloudValue {
  const CloudValue({
    required this.key,
    required this.value,
    required this.version,
    this.updated,
  });

  factory CloudValue.fromJson(Map<String, Object?> json) => CloudValue(
    key: stringOf(json, 'key'),
    value: json['value'],
    version: intOf(json, 'version'),
    updated: timeOf(json, 'updated'),
  );

  final String key;

  /// What was saved, as JSON decodes it: a map, list, string, number, bool
  /// or null.
  final Object? value;

  /// 1 when first saved, and one more each change. Give it back as
  /// `ifVersion` to change the key only if no other device has since.
  final int version;

  /// When it last changed.
  final DateTime? updated;
}

/// The signed-in player's data in the cloud, their public data (any player
/// of the game may read it), and the game's own data, which its developer
/// sets in the dashboard.
///
/// ```dart
/// final data = JustCloudData(players);
/// final version = await data.set('progress', {'level': 3});
/// final progress = await data.get('progress');
/// ```
///
/// Keys are 1–64 letters, digits, `_`, `.` or `-`, not starting with `.` or
/// `-`. A value is any JSON up to 16 KB, and one call changes up to 32 KB
/// of values; a player keeps up to 200 keys and 256 KB in a game, their data
/// and public data together. Each player has a budget of reads and writes a
/// minute: past it, a [DataException] with status 429 says to wait a moment.
/// `jcs.` keys are the SDK's own ([JustCloudSync] keeps the engine's
/// services under one).
///
/// Changes are all or none. Give `ifVersion` (0: the key isn't there yet)
/// to change a key only if no other device has since; if one has, a
/// [DataException] with status 409 says the [DataException.versions] now.
class JustCloudData {
  /// [apiUrl] defaults to `JustCloud.initialize`'s options, then
  /// `JUST_CLOUD_DATA_API`. Calls send [auth]'s API key.
  JustCloudData(
    JustCloudAuthProvider auth, {
    String? apiUrl,
    http.Client? client,
  }) : _api = DataApi(auth, apiUrl: apiUrl, client: client);

  /// For tests: calls through [api].
  JustCloudData.using(DataApi api) : _api = api;

  final DataApi _api;

  /// The most keys one read asks for; more are read in turns.
  static const readKeys = 20;

  /// The most changes one call makes.
  static const changes = 10;

  // ── The player's data ─────────────────────────────────────────────────────

  /// [key]'s value, or null when there's none.
  Future<CloudValue?> get(String key) async => (await getAll(keys: [key]))[key];

  /// The player's values by key: those of [keys], or all of them.
  Future<Map<String, CloudValue>> getAll({Iterable<String>? keys}) =>
      _read('data', keys);

  /// Saves [value] as [key]: its new version.
  Future<int> set(String key, Object? value, {int? ifVersion}) async =>
      (await setMany({key: value}, ifVersions: {key: ?ifVersion}))[key]!;

  /// Saves [values] and deletes [delete], all or none: each key's new
  /// version (0 for one deleted). [ifVersions] holds keys' versions to
  /// change them only at. Up to 10 changes.
  Future<Map<String, int>> setMany(
    Map<String, Object?> values, {
    Iterable<String> delete = const [],
    Map<String, int> ifVersions = const {},
  }) => _change('data', values, delete, ifVersions);

  /// Deletes [key].
  Future<void> delete(String key, {int? ifVersion}) =>
      setMany(const {}, delete: [key], ifVersions: {key: ?ifVersion});

  // ── Public data ───────────────────────────────────────────────────────────

  /// [player]'s public values (their ID, or `me`): those of [keys], or all.
  Future<Map<String, CloudValue>> getPublic(
    String player, {
    Iterable<String>? keys,
  }) => _read('public/${Uri.encodeComponent(player)}', keys);

  /// Saves [value] as the player's public [key]: its new version.
  Future<int> setPublic(String key, Object? value, {int? ifVersion}) async =>
      (await setPublicMany({key: value}, ifVersions: {key: ?ifVersion}))[key]!;

  /// As [setMany], for public data.
  Future<Map<String, int>> setPublicMany(
    Map<String, Object?> values, {
    Iterable<String> delete = const [],
    Map<String, int> ifVersions = const {},
  }) => _change('public', values, delete, ifVersions);

  /// Deletes the player's public [key].
  Future<void> deletePublic(String key, {int? ifVersion}) =>
      setPublicMany(const {}, delete: [key], ifVersions: {key: ?ifVersion});

  // ── The game's data ───────────────────────────────────────────────────────

  /// The game's values, which its developer sets in the dashboard (tuning,
  /// events, messages): those of [keys], or all. Read only; they may be a
  /// minute old.
  Future<Map<String, CloudValue>> gameData({Iterable<String>? keys}) =>
      _read('game-data', keys);

  /// Lets go of the HTTP client it made.
  void dispose() => _api.close();

  // ── Inside ────────────────────────────────────────────────────────────────

  Future<Map<String, CloudValue>> _read(
    String path,
    Iterable<String>? keys,
  ) => readValues(_api, path, keys);

  Future<Map<String, int>> _change(
    String path,
    Map<String, Object?> values,
    Iterable<String> delete,
    Map<String, int> ifVersions,
  ) => changeValues(_api, path, values, delete, ifVersions);
}

/// The values at [path] (`data`, `public/{player}`, `game-data`, a
/// community game's `community/{id}/data`): those of [keys], 20 a read, or
/// all of them.
Future<Map<String, CloudValue>> readValues(
  DataApi api,
  String path,
  Iterable<String>? keys,
) async {
  final all = keys?.toSet().toList();
  // All of them in one read, or those asked for, 20 at a time.
  final reads = all == null
      ? [null]
      : [
          for (var i = 0; i < all.length; i += JustCloudData.readKeys)
            all.sublist(i, min(i + JustCloudData.readKeys, all.length)),
        ];
  final values = <String, CloudValue>{};
  for (final some in reads) {
    final json = await api.call(
      'GET',
      path,
      query: {if (some != null) 'keys': some.join(',')},
    );
    for (final item in listOf(json, 'items')) {
      final value = CloudValue.fromJson(item);
      values[value.key] = value;
    }
  }
  return values;
}

/// Saves [values] and deletes [delete] at [path], all or none: each key's
/// new version (0 for one deleted).
Future<Map<String, int>> changeValues(
  DataApi api,
  String path,
  Map<String, Object?> values,
  Iterable<String> delete,
  Map<String, int> ifVersions,
) async {
  final deleting = delete.toSet();
  if (values.isEmpty && deleting.isEmpty) return const {};
  final json = await api.call(
    'POST',
    path,
    body: {
      'set': [
        for (final MapEntry(:key, :value) in values.entries)
          {'key': key, 'value': value, 'ifVersion': ?ifVersions[key]},
      ],
      'delete': [
        for (final key in deleting)
          {'key': key, 'ifVersion': ?ifVersions[key]},
      ],
    },
  );
  final versions = json['versions'];
  return {
    if (versions is Map)
      for (final MapEntry(:key, :value) in versions.entries)
        if (value is num) '$key': value.toInt(),
  };
}
