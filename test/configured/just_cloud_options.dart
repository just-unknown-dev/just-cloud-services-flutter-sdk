// Written from just_cloud_services.json by:
//   dart run just_cloud_services_flutter_sdk:configure --android skyline-sprint:android:7f3k2m9q1x
// Don't change it here: download the config again from the
// dashboard, and run the command again.
// ignore_for_file: type=lint

import 'package:flutter/foundation.dart'
    show TargetPlatform, defaultTargetPlatform, kIsWeb;
import 'package:just_cloud_services_flutter_sdk/just_cloud_services_flutter_sdk.dart';

/// Just Cloud Services' options for skyline-sprint: one app for each
/// platform the game is built for. As the game starts:
///
/// ```dart
/// JustCloud.initialize(DefaultJustCloudOptions.currentPlatform);
/// ```
///
/// Nothing here is secret: the API keys ship in the game, and
/// only say which of its apps is calling.
abstract final class DefaultJustCloudOptions {
  /// The environments it has options for.
  static const List<String> environments = ['production'];

  /// The options for the platform the game runs on, in the environment
  /// it's built for: the one `--dart-define=JUST_CLOUD_ENV=…` names,
  /// or production without it. Throws an [UnsupportedError] for an
  /// environment or a platform it has no options for.
  static JustCloudOptions get currentPlatform {
    const chosen = String.fromEnvironment('JUST_CLOUD_ENV');
    return forEnvironment(chosen.isEmpty ? 'production' : chosen);
  }

  /// The options for the platform the game runs on, in the environment
  /// [name], one of [environments]. Throws an [UnsupportedError] for
  /// another, or for a platform the environment has no app for.
  static JustCloudOptions forEnvironment(String name) {
    switch (name) {
      case 'production':
        return _production;
      default:
        throw UnsupportedError(
          'skyline-sprint has no options here for "$name", only for '
          'production: download '
          'just_cloud_services.$name.json from the project\'s settings in '
          'the dashboard, with $name chosen, and run '
          '`dart run just_cloud_services_flutter_sdk:configure`.',
        );
    }
  }

  /// The options for the platform the game runs on, in production. Throws
  /// an [UnsupportedError] on one it has no app for.
  static JustCloudOptions get _production {
    if (kIsWeb) {
      return web;
    }
    switch (defaultTargetPlatform) {
      case TargetPlatform.android:
        return android;
      case TargetPlatform.iOS:
        return ios;
      default:
        throw UnsupportedError(
          'skyline-sprint has no ${defaultTargetPlatform.name} app in '
          'just_cloud_services.json: add one in the project\'s settings '
          'in the dashboard, download the config again, and run '
          '`dart run just_cloud_services_flutter_sdk:configure`.',
        );
    }
  }

  /// The android app, Skyline Sprint (com.example.skylinesprint).
  static const JustCloudOptions android = JustCloudOptions(
    game: 'skyline-sprint',
    playersApi: 'https://players.example.on.aws/',
    dataApi: 'https://data.example.on.aws/',
    playersGoogleClientId: '1234-abc.apps.googleusercontent.com',
    appId: 'skyline-sprint:android:7f3k2m9q1x',
    apiKey: 'jcs_4Kq9xT2mVb7Lw3Np8Rz5Hc6Jd1Fg0YsA',
  );

  /// The ios app, Skyline Sprint (com.example.skylinesprint).
  static const JustCloudOptions ios = JustCloudOptions(
    game: 'skyline-sprint',
    playersApi: 'https://players.example.on.aws/',
    dataApi: 'https://data.example.on.aws/',
    playersGoogleClientId: '1234-abc.apps.googleusercontent.com',
    appId: 'skyline-sprint:ios:q8c2v6n4zp',
    apiKey: 'jcs_9Wn2Bv5Xc8Mz1Lq4Kt7Rp3Hs6Dj0GfHk',
  );

  /// The web app, Skyline Sprint on the web.
  static const JustCloudOptions web = JustCloudOptions(
    game: 'skyline-sprint',
    playersApi: 'https://players.example.on.aws/',
    dataApi: 'https://data.example.on.aws/',
    playersGoogleClientId: '1234-abc.apps.googleusercontent.com',
    appId: 'skyline-sprint:web:m3x9k2b7wd',
    apiKey: 'jcs_2Hf7Jk0Lp5Qr8Ts1Vw4Xy6Zb3Cd9NmRt',
  );
}
