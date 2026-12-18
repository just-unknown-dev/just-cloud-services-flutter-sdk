// Written from just_cloud_services.json by:
//   dart run just_cloud_services_flutter_sdk:configure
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
      throw UnsupportedError(
        'skyline-sprint has no web app in '
        'just_cloud_services.json: add one in the project\'s settings '
        'in the dashboard, download the config again, and run '
        '`dart run just_cloud_services_flutter_sdk:configure`.',
      );
    }
    switch (defaultTargetPlatform) {
      case TargetPlatform.macOS:
        return macos;
      case TargetPlatform.windows:
        return windows;
      case TargetPlatform.linux:
        return linux;
      default:
        throw UnsupportedError(
          'skyline-sprint has no ${defaultTargetPlatform.name} app in '
          'just_cloud_services.json: add one in the project\'s settings '
          'in the dashboard, download the config again, and run '
          '`dart run just_cloud_services_flutter_sdk:configure`.',
        );
    }
  }

  /// The macos app, Skyline Sprint for Mac (com.example.skylinesprint.mac).
  static const JustCloudOptions macos = JustCloudOptions(
    game: 'skyline-sprint',
    playersApi: 'https://players.example.on.aws/',
    dataApi: 'https://data.example.on.aws/',
    appId: 'skyline-sprint:macos:k4j8h2g6f0',
    apiKey: 'jcs_Mac0Mac1Mac2Mac3Mac4Mac5Mac6Mac7',
  );

  /// The windows app, Skyline Sprint on Steam.
  static const JustCloudOptions windows = JustCloudOptions(
    game: 'skyline-sprint',
    playersApi: 'https://players.example.on.aws/',
    dataApi: 'https://data.example.on.aws/',
    appId: 'skyline-sprint:windows:w1n2d3o4w5',
    apiKey: 'jcs_Win0Win1Win2Win3Win4Win5Win6Win7',
  );

  /// The linux app, Skyline Sprint on Linux.
  static const JustCloudOptions linux = JustCloudOptions(
    game: 'skyline-sprint',
    playersApi: 'https://players.example.on.aws/',
    dataApi: 'https://data.example.on.aws/',
    appId: 'skyline-sprint:linux:l1n2u3x4y5',
    apiKey: 'jcs_Lnx0Lnx1Lnx2Lnx3Lnx4Lnx5Lnx6Lnx7',
  );
}
