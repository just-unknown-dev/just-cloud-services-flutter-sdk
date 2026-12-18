// Written from just_cloud_services.json, just_cloud_services.dev.json and just_cloud_services.uat.json by:
//   dart run just_cloud_services_flutter_sdk:configure --android skyline-sprint:android:7f3k2m9q1x --android skyline-sprint--dev:android:d3vb2n8v4c
// Don't change it here: download the configs again from the
// dashboard, and run the command again.
// ignore_for_file: type=lint

import 'package:flutter/foundation.dart'
    show TargetPlatform, defaultTargetPlatform, kIsWeb;
import 'package:just_cloud_services_flutter_sdk/just_cloud_services_flutter_sdk.dart';

/// Just Cloud Services' options for skyline-sprint: one app for each
/// platform the game is built for, in each of the project's
/// environments here ([environments]). As the game starts:
///
/// ```dart
/// JustCloud.initialize(DefaultJustCloudOptions.currentPlatform);
/// ```
///
/// Build with `--dart-define=JUST_CLOUD_ENV=dev` for dev's
/// options, and without it for production's.
///
/// Nothing here is secret: the API keys ship in the game, and
/// only say which of its apps is calling.
abstract final class DefaultJustCloudOptions {
  /// The environments it has options for.
  static const List<String> environments = ['production', 'dev', 'uat'];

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
      case 'dev':
        return _dev;
      case 'uat':
        return _uat;
      default:
        throw UnsupportedError(
          'skyline-sprint has no options here for "$name", only for '
          'production, dev and uat: download '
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

  /// The options for the platform the game runs on, in dev. Throws
  /// an [UnsupportedError] on one it has no app for.
  static JustCloudOptions get _dev {
    if (kIsWeb) {
      return devWeb;
    }
    switch (defaultTargetPlatform) {
      case TargetPlatform.android:
        return devAndroid;
      default:
        throw UnsupportedError(
          'skyline-sprint--dev has no ${defaultTargetPlatform.name} app in '
          'just_cloud_services.dev.json: add one in the project\'s settings '
          'in the dashboard, download the config again, and run '
          '`dart run just_cloud_services_flutter_sdk:configure`.',
        );
    }
  }

  /// The android app in dev, Skyline Sprint (dev, beta) (com.example.skylinesprint.devbeta).
  static const JustCloudOptions devAndroid = JustCloudOptions(
    game: 'skyline-sprint--dev',
    environment: 'dev',
    playersApi: 'https://players.example.on.aws/',
    dataApi: 'https://data.example.on.aws/',
    playersGoogleClientId: '1234-abc.apps.googleusercontent.com',
    appId: 'skyline-sprint--dev:android:d3vb2n8v4c',
    apiKey: 'jcs_DvB0DvB1DvB2DvB3DvB4DvB5DvB6DvB7',
  );

  /// The web app in dev, Skyline Sprint on the web (dev).
  static const JustCloudOptions devWeb = JustCloudOptions(
    game: 'skyline-sprint--dev',
    environment: 'dev',
    playersApi: 'https://players.example.on.aws/',
    dataApi: 'https://data.example.on.aws/',
    playersGoogleClientId: '1234-abc.apps.googleusercontent.com',
    appId: 'skyline-sprint--dev:web:d3vm3x9k2b',
    apiKey: 'jcs_DvW0DvW1DvW2DvW3DvW4DvW5DvW6DvW7',
  );

  /// The options for the platform the game runs on, in uat. Throws
  /// an [UnsupportedError] on one it has no app for.
  static JustCloudOptions get _uat {
    if (kIsWeb) {
      throw UnsupportedError(
        'skyline-sprint--uat has no web app in '
        'just_cloud_services.uat.json: add one in the project\'s settings '
        'in the dashboard, download the config again, and run '
        '`dart run just_cloud_services_flutter_sdk:configure`.',
      );
    }
    switch (defaultTargetPlatform) {
      case TargetPlatform.iOS:
        return uatIos;
      case TargetPlatform.macOS:
        return uatMacos;
      default:
        throw UnsupportedError(
          'skyline-sprint--uat has no ${defaultTargetPlatform.name} app in '
          'just_cloud_services.uat.json: add one in the project\'s settings '
          'in the dashboard, download the config again, and run '
          '`dart run just_cloud_services_flutter_sdk:configure`.',
        );
    }
  }

  /// The ios app in uat, Skyline Sprint (uat) (com.example.skylinesprint.uat).
  static const JustCloudOptions uatIos = JustCloudOptions(
    game: 'skyline-sprint--uat',
    environment: 'uat',
    playersApi: 'https://players.example.on.aws/',
    dataApi: 'https://data.example.on.aws/',
    appId: 'skyline-sprint--uat:ios:u4tq8c2v6n',
    apiKey: 'jcs_Uat0Uat1Uat2Uat3Uat4Uat5Uat6Uat7',
  );

  /// The macos app in uat, Skyline Sprint for Mac (uat) (com.example.skylinesprint.uat.mac).
  static const JustCloudOptions uatMacos = JustCloudOptions(
    game: 'skyline-sprint--uat',
    environment: 'uat',
    playersApi: 'https://players.example.on.aws/',
    dataApi: 'https://data.example.on.aws/',
    appId: 'skyline-sprint--uat:macos:u4tk4j8h2g',
    apiKey: 'jcs_UaM0UaM1UaM2UaM3UaM4UaM5UaM6UaM7',
  );
}
