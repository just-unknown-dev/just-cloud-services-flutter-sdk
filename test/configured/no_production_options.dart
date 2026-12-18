// Written from just_cloud_services.dev.json and just_cloud_services.uat.json by:
//   dart run just_cloud_services_flutter_sdk:configure --android skyline-sprint--dev:android:d3v8k2m9q1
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
/// options: there are no production options here to take
/// without it.
///
/// Nothing here is secret: the API keys ship in the game, and
/// only say which of its apps is calling.
abstract final class DefaultJustCloudOptions {
  /// The environments it has options for.
  static const List<String> environments = ['dev', 'uat'];

  /// The options for the platform the game runs on, in the environment
  /// it's built for: the one `--dart-define=JUST_CLOUD_ENV=…` names,
  /// which it needs: there are no production options here.
  /// Throws an [UnsupportedError] without one, or for an environment
  /// or a platform it has no options for.
  static JustCloudOptions get currentPlatform {
    const chosen = String.fromEnvironment('JUST_CLOUD_ENV');
    if (chosen.isEmpty) {
      throw UnsupportedError(
        'skyline-sprint has options here for '
        'dev and uat, and none for production: '
        'choose one as the game is built, with '
        '--dart-define=JUST_CLOUD_ENV=dev, say.',
      );
    }
    return forEnvironment(chosen);
  }

  /// The options for the platform the game runs on, in the environment
  /// [name], one of [environments]. Throws an [UnsupportedError] for
  /// another, or for a platform the environment has no app for.
  static JustCloudOptions forEnvironment(String name) {
    switch (name) {
      case 'dev':
        return _dev;
      case 'uat':
        return _uat;
      default:
        throw UnsupportedError(
          'skyline-sprint has no options here for "$name", only for '
          'dev and uat: download '
          'just_cloud_services.$name.json from the project\'s settings in '
          'the dashboard, with $name chosen, and run '
          '`dart run just_cloud_services_flutter_sdk:configure`.',
        );
    }
  }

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

  /// The android app in dev, Skyline Sprint (dev) (com.example.skylinesprint.dev).
  static const JustCloudOptions devAndroid = JustCloudOptions(
    game: 'skyline-sprint--dev',
    environment: 'dev',
    playersApi: 'https://players.example.on.aws/',
    dataApi: 'https://data.example.on.aws/',
    playersGoogleClientId: '1234-abc.apps.googleusercontent.com',
    appId: 'skyline-sprint--dev:android:d3v8k2m9q1',
    apiKey: 'jcs_Dev0Dev1Dev2Dev3Dev4Dev5Dev6Dev7',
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
