/// Players' display names, as leaderboards show them
/// (docs/design/cloud-data-leaderboards.md, "Leaderboards").
library;

import 'package:http/http.dart' as http;

import 'data_api.dart';
import 'just_cloud_auth_provider.dart';

/// A player's name in a game.
class PlayerName {
  const PlayerName({required this.name, required this.chosen});

  factory PlayerName.fromJson(Map<String, Object?> json) =>
      PlayerName(name: stringOf(json, 'name'), chosen: json['chosen'] == true);

  final String name;

  /// Whether the player chose it. Until they do, or after the game's
  /// developer resets it, it's "Player" and the start of their ID.
  final bool chosen;
}

/// The signed-in player's name in the game, which its leaderboards show.
///
/// A name is 3–20 letters, digits, spaces, `_`, `.` or `-` (single spaces,
/// not at either end), in any script. Rude names are refused, and so are
/// ones like "Player ABC234", kept for players who haven't chosen; the
/// game's developer can reset one. It changes at most once a minute; the
/// player's scores in each board's current period take the new name.
class JustCloudNames {
  /// [apiUrl] defaults to `JustCloud.initialize`'s options, then
  /// `JUST_CLOUD_DATA_API`. Calls send [auth]'s API key.
  JustCloudNames(
    JustCloudAuthProvider auth, {
    String? apiUrl,
    http.Client? client,
  }) : _api = DataApi(auth, apiUrl: apiUrl, client: client);

  /// For tests: calls through [api].
  JustCloudNames.using(DataApi api) : _api = api;

  final DataApi _api;

  /// The player's name.
  Future<PlayerName> name() async =>
      PlayerName.fromJson(await _api.call('GET', 'name'));

  /// Gives the player [name]. A [DataException] says why one isn't taken
  /// (400), or that they changed it under a minute ago (429).
  Future<PlayerName> setName(String name) async =>
      PlayerName.fromJson(await _api.call('PUT', 'name', body: {'name': name}));

  /// Lets go of the HTTP client it made.
  void dispose() => _api.close();
}
