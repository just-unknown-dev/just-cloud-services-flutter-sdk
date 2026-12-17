/// `just_cloud_services.json`, the config file a project's settings give in
/// the dashboard (docs/design/apps-app-check.md, "The config file"): read,
/// and checked. Pure Dart, with no Flutter, so that the `configure` command
/// can read it too.
library;

/// A platform a game's app is built for, as the config names it.
enum JustCloudPlatform {
  android,
  ios,
  macos,
  web,
  windows,
  linux;

  /// The platform named [name] in the config (`android`, `ios`, `macos`,
  /// `web`, `windows` or `linux`), or null.
  static JustCloudPlatform? tryParse(String name) {
    for (final platform in values) {
      if (platform.name == name) return platform;
    }
    return null;
  }
}

/// One of the project's apps, as the config lists it.
class ConfigApp {
  const ConfigApp({
    required this.appId,
    required this.platform,
    required this.nickname,
    required this.apiKey,
    this.package,
    this.bundle,
  });

  /// `{game}:{platform}:{10 letters and digits}`.
  final String appId;
  final JustCloudPlatform platform;
  final String nickname;

  /// `jcs_` and 32 letters and digits. Not a secret: it ships in the game.
  final String apiKey;

  /// Android's package name, as registered.
  final String? package;

  /// iOS's or macOS's bundle ID, as registered.
  final String? bundle;

  /// The nickname, and the package or bundle: how a person tells the app
  /// from the platform's others.
  String get label => [nickname, ?package, ?bundle].join(', ');
}

/// A project's config file, checked: everything the SDK needs is there and
/// well formed. Fields it doesn't know are skipped, for later versions of
/// the dashboard to add.
class ConfigFile {
  const ConfigFile({
    required this.game,
    required this.playersApi,
    required this.dataApi,
    required this.apps,
    this.playersGoogleClientId,
  });

  /// Reads [json], the decoded `just_cloud_services.json`. Throws a
  /// [FormatException] listing every problem.
  factory ConfigFile.fromJson(Object? json) {
    if (json is! Map) {
      throw const FormatException(
        "The config isn't a JSON object: download just_cloud_services.json "
        "again from the project's settings in the dashboard.",
      );
    }
    final version = json['version'];
    if (version != supportedVersion) {
      throw FormatException(switch (version) {
        null => 'The config has no "version": download it again.',
        int newer when newer > supportedVersion =>
          'The config is version $newer, and this SDK reads version '
              '$supportedVersion: update just_cloud_services_flutter_sdk.',
        _ =>
          'The config\'s "version" is ${_shown(version)}, not '
              '$supportedVersion: download it again.',
      });
    }
    final problems = <String>[];
    String? text(Map<dynamic, dynamic> from, String field, String where) {
      final value = from[field];
      if (value is String && value.trim().isNotEmpty) return value.trim();
      problems.add(
        value == null
            ? '$where has no "$field".'
            : '$where\'s "$field" is ${_shown(value)}, not text.',
      );
      return null;
    }

    String? optional(Map<dynamic, dynamic> from, String field, String where) {
      final value = from[field];
      if (value == null) return null;
      if (value is String) return value.trim().isEmpty ? null : value.trim();
      problems.add('$where\'s "$field" is ${_shown(value)}, not text.');
      return null;
    }

    var game = text(json, 'game', 'The config');
    if (game != null && !_game.hasMatch(game)) {
      problems.add(
        'The config\'s "game" is "$game": a project ID is 3 to 40 lowercase '
        'letters, digits and "-", starting with a letter or digit.',
      );
      game = null;
    }
    String? address(String field) {
      final value = text(json, field, 'The config');
      if (value == null) return null;
      final url = Uri.tryParse(value);
      if (url == null ||
          !(url.isScheme('https') || url.isScheme('http')) ||
          url.host.isEmpty ||
          url.hasQuery ||
          url.hasFragment) {
        problems.add(
          'The config\'s "$field" is "$value": an https:// address.',
        );
        return null;
      }
      return value;
    }

    final playersApi = address('playersApi');
    final dataApi = address('dataApi');
    final googleClientId = optional(
      json,
      'playersGoogleClientId',
      'The config',
    );

    final apps = <ConfigApp>[];
    final list = json['apps'];
    if (list is! List) {
      problems.add(
        list == null
            ? 'The config has no "apps".'
            : 'The config\'s "apps" is ${_shown(list)}, not a list.',
      );
    } else {
      final seen = <String>{};
      for (final (i, item) in list.indexed) {
        final where = 'apps[$i]';
        if (item is! Map) {
          problems.add('$where is ${_shown(item)}, not an object.');
          continue;
        }
        final appId = text(item, 'appId', where);
        final named = text(item, 'platform', where);
        final nickname = optional(item, 'nickname', where);
        final apiKey = text(item, 'apiKey', where);
        final package = optional(item, 'package', where);
        final bundle = optional(item, 'bundle', where);
        final platform = named == null
            ? null
            : JustCloudPlatform.tryParse(named);
        if (named != null && platform == null) {
          problems.add(
            '$where\'s "platform" is "$named": one of '
            '${JustCloudPlatform.values.map((p) => p.name).join(', ')}.',
          );
        }
        if (appId != null) {
          final parts = appId.split(':');
          if (parts.length != 3 || !_appCode.hasMatch(parts[2])) {
            problems.add(
              '$where\'s "appId" is "$appId": one like '
              '"${game ?? '{game}'}:${named ?? '{platform}'}:7f3k2m9q1x".',
            );
          } else if (game != null && parts[0] != game) {
            problems.add('$where ($appId) isn\'t one of $game\'s apps.');
          } else if (platform != null && parts[1] != named) {
            problems.add(
              '$where ($appId) says its platform is "$named", and its ID '
              '"${parts[1]}".',
            );
          } else if (!seen.add(appId)) {
            problems.add('$where ($appId) is listed twice.');
          }
        }
        if (apiKey != null && !_apiKey.hasMatch(apiKey)) {
          problems.add(
            '$where${appId == null ? '' : ' ($appId)'} has an "apiKey" that '
            'isn\'t one: "jcs_" and letters and digits.',
          );
        }
        if (appId != null && platform != null && apiKey != null) {
          apps.add(
            ConfigApp(
              appId: appId,
              platform: platform,
              nickname: nickname ?? appId,
              apiKey: apiKey,
              package: package,
              bundle: bundle,
            ),
          );
        }
      }
    }
    if (problems.isNotEmpty) {
      throw FormatException(
        problems.length == 1
            ? 'The config has a problem: ${problems.single}'
            : 'The config has ${problems.length} problems:\n'
                  '${problems.map((p) => '- $p').join('\n')}',
      );
    }
    return ConfigFile(
      game: game!,
      playersApi: playersApi!,
      dataApi: dataApi!,
      playersGoogleClientId: googleClientId,
      apps: List.unmodifiable(apps),
    );
  }

  /// The config file's format, `version` in it.
  static const supportedVersion = 1;

  /// Its file name, as the dashboard gives it.
  static const fileName = 'just_cloud_services.json';

  /// The project's ID: its game's name on Play.
  final String game;

  /// The players API's address.
  final String playersApi;

  /// The data API's address.
  final String dataApi;

  /// The players' Google OAuth client ID, when the platform has one.
  final String? playersGoogleClientId;

  /// The project's apps, in the config's order.
  final List<ConfigApp> apps;

  /// The apps for [platform].
  List<ConfigApp> appsFor(JustCloudPlatform platform) => [
    for (final app in apps)
      if (app.platform == platform) app,
  ];

  /// The app [appId], or null.
  ConfigApp? app(String appId) {
    for (final app in apps) {
      if (app.appId == appId) return app;
    }
    return null;
  }
}

/// A project ID (the platform's SLUG).
final _game = RegExp(r'^[a-z0-9][a-z0-9-]{2,39}$');

/// The random part of an app ID.
final _appCode = RegExp(r'^[a-z0-9]{10}$');

/// An API key: `jcs_` and 32 letters and digits, as the platform makes
/// them; a few more or fewer are taken too, so that only a key that can't
/// be one is refused here.
final _apiKey = RegExp(r'^jcs_[A-Za-z0-9]{16,64}$');

/// [value] as a problem shows it: short, and in JSON's words.
String _shown(Object? value) => switch (value) {
  String() => '"$value"',
  List() => 'a list',
  Map() => 'an object',
  null => 'null',
  _ => '$value',
};
