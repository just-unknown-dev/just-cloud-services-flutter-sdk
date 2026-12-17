/// A game's settings for Just Cloud Services, from its config file
/// (docs/design/apps-app-check.md, "The SDK"), and the defaults every class
/// takes from them.
library;

import 'package:flutter/foundation.dart';

import 'app_identity.dart';
import 'config.dart' as config;
import 'config_file.dart';

/// What a game needs to reach Just Cloud Services, as one app of its
/// project: the project's ID, the APIs' addresses and the app's API key.
///
/// `dart run just_cloud_services_flutter_sdk:configure` writes them, from
/// the config file the dashboard gives, to `lib/just_cloud_options.dart`:
///
/// ```dart
/// import 'just_cloud_options.dart';
///
/// JustCloud.initialize(DefaultJustCloudOptions.currentPlatform);
/// final players = JustCloudAuthProvider();
/// ```
///
/// Nothing in them is secret, the API key included: they ship in the game.
@immutable
class JustCloudOptions {
  /// Options as given. Those left out fall back to the `--dart-define`s
  /// (`JUST_CLOUD_PLAYERS_API`, `JUST_CLOUD_DATA_API`,
  /// `JUST_CLOUD_PLAYERS_GOOGLE_CLIENT_ID`, `JUST_CLOUD_API_KEY`).
  const JustCloudOptions({
    required this.game,
    this.playersApi,
    this.dataApi,
    this.playersGoogleClientId,
    this.appId,
    this.apiKey,
  });

  /// The options for one app in [json], the decoded
  /// `just_cloud_services.json`: the app [appId], or else the only one for
  /// [platform] (the platform the game runs on, unless given).
  ///
  /// Throws a [FormatException] listing what's wrong with a config this SDK
  /// can't read; an [ArgumentError] when [appId] isn't in it, or when the
  /// platform has several apps and no [appId] says which; and an
  /// [UnsupportedError] when the platform has none.
  factory JustCloudOptions.fromConfig(
    Map<String, dynamic> json, {
    String? appId,
    JustCloudPlatform? platform,
  }) {
    final file = ConfigFile.fromJson(json);
    final ConfigApp app;
    if (appId != null) {
      final found = file.app(appId);
      if (found == null) {
        throw ArgumentError.value(
          appId,
          'appId',
          'isn\'t one of the config\'s apps '
              '(${file.apps.map((a) => a.appId).join(', ')})',
        );
      }
      if (platform != null && found.platform != platform) {
        throw ArgumentError.value(
          appId,
          'appId',
          'is an app for ${found.platform.name}, not ${platform.name}',
        );
      }
      app = found;
    } else {
      final on = platform ?? runningPlatform();
      final apps = on == null ? const <ConfigApp>[] : file.appsFor(on);
      if (apps.isEmpty) {
        throw UnsupportedError(
          on == null
              ? 'Just Cloud Services has no apps for this platform.'
              : '${file.game} has no ${on.name} app in its config: add one '
                    'in the project\'s settings in the dashboard, and '
                    'download the config again.',
        );
      }
      if (apps.length > 1) {
        throw ArgumentError(
          '${file.game} has ${apps.length} ${on!.name} apps in its config '
          '(${apps.map((a) => a.appId).join(', ')}): give fromConfig the '
          'appId of this build\'s.',
        );
      }
      app = apps.single;
    }
    return JustCloudOptions(
      game: file.game,
      playersApi: file.playersApi,
      dataApi: file.dataApi,
      playersGoogleClientId: file.playersGoogleClientId,
      appId: app.appId,
      apiKey: app.apiKey,
    );
  }

  /// The project's ID: the game's name on Play (its subdomain).
  final String game;

  /// The players API's address.
  final String? playersApi;

  /// The data API's address.
  final String? dataApi;

  /// The players' Google OAuth client ID, for Google sign-in.
  final String? playersGoogleClientId;

  /// The app's ID in the project, `{game}:{platform}:{10 letters and
  /// digits}`.
  final String? appId;

  /// The app's API key, sent with every call to the players API and the
  /// data API. Not a secret.
  final String? apiKey;

  @override
  bool operator ==(Object other) =>
      other is JustCloudOptions &&
      other.game == game &&
      other.playersApi == playersApi &&
      other.dataApi == dataApi &&
      other.playersGoogleClientId == playersGoogleClientId &&
      other.appId == appId &&
      other.apiKey == apiKey;

  @override
  int get hashCode => Object.hash(
    game,
    playersApi,
    dataApi,
    playersGoogleClientId,
    appId,
    apiKey,
  );

  @override
  String toString() =>
      'JustCloudOptions(game: $game${appId == null ? '' : ', appId: $appId'})';
}

/// Just Cloud Services' defaults for the game.
///
/// ```dart
/// JustCloud.initialize(DefaultJustCloudOptions.currentPlatform);
/// ```
///
/// Each class takes from [options] what it isn't given: the game, the APIs'
/// addresses, the Google client ID and the API key. What a class is given
/// comes first, then [options], then the `--dart-define`s.
abstract final class JustCloud {
  static JustCloudOptions? _options;

  /// Makes [options] the default for every class made after it. Call it
  /// before making them, as the game starts. Calling it again changes the
  /// defaults for classes made afterwards only.
  static void initialize(JustCloudOptions options) => _options = options;

  /// The options [initialize] was given, or null.
  static JustCloudOptions? get options => _options;

  /// For tests: as if [initialize] had never been called.
  @visibleForTesting
  static void reset() => _options = null;
}

/// [given], or the game in [JustCloud.options]. Throws a [StateError],
/// naming [who], when there's neither.
String gameOr(String? given, String who) {
  final game = _set(given) ?? _set(JustCloud.options?.game);
  if (game != null) return game;
  throw StateError(
    '$who has no game: give it game:, or call '
    'JustCloud.initialize(DefaultJustCloudOptions.currentPlatform) first.',
  );
}

/// The players API's address: [JustCloud.options]', or
/// `JUST_CLOUD_PLAYERS_API`.
String defaultPlayersApi() =>
    _set(JustCloud.options?.playersApi) ?? config.playersApiUrl;

/// The data API's address: [JustCloud.options]', or `JUST_CLOUD_DATA_API`.
String defaultDataApi() =>
    _set(JustCloud.options?.dataApi) ?? config.dataApiUrl;

/// The players' Google client ID: [JustCloud.options]', or
/// `JUST_CLOUD_PLAYERS_GOOGLE_CLIENT_ID`.
String defaultGoogleClientId() =>
    _set(JustCloud.options?.playersGoogleClientId) ??
    config.playersGoogleClientId;

/// The API key for [game]: [JustCloud.options]' when they're [game]'s (a
/// key works for its own game only), or `JUST_CLOUD_API_KEY`; null for
/// none.
String? defaultApiKey(String game) {
  final options = JustCloud.options;
  return (options != null && options.game == game
          ? _set(options.apiKey)
          : null) ??
      _set(config.apiKey);
}

String? _set(String? value) => value == null || value.isEmpty ? null : value;
