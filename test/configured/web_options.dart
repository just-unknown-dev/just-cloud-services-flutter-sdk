// Written from just_cloud_services.json by:
//   dart run just_cloud_services_flutter_sdk:configure
// Don't change it here: download the config again from the
// dashboard, and run the command again.
// ignore_for_file: type=lint

import 'package:flutter/foundation.dart' show defaultTargetPlatform, kIsWeb;
import 'package:just_cloud_services_flutter_sdk/just_cloud_services_flutter_sdk.dart';

/// Just Cloud Services' options for arcade-classics: one app for each
/// platform the game is built for. As the game starts:
///
/// ```dart
/// JustCloud.initialize(DefaultJustCloudOptions.currentPlatform);
/// ```
///
/// Nothing here is secret: the API keys ship in the game, and
/// only say which of its apps is calling.
abstract final class DefaultJustCloudOptions {
  /// The options for the platform the game runs on. Throws an
  /// [UnsupportedError] on one the project has no app for.
  static JustCloudOptions get currentPlatform {
    if (kIsWeb) {
      return web;
    }
    throw UnsupportedError(
      'arcade-classics has no ${defaultTargetPlatform.name} app in '
      'just_cloud_services.json: add one in the project\'s settings '
      'in the dashboard, download the config again, and run '
      '`dart run just_cloud_services_flutter_sdk:configure`.',
    );
  }

  /// The web app, Arcade's $1 classics.
  static const JustCloudOptions web = JustCloudOptions(
    game: 'arcade-classics',
    playersApi: 'https://players.example/stage\$1/',
    dataApi: 'https://data.example/it\'s/',
    playersGoogleClientId: '42-web.apps.googleusercontent.com',
    appId: 'arcade-classics:web:a1b2c3d4e5',
    apiKey: 'jcs_Web0Web1Web2Web3Web4Web5Web6Web7',
  );
}
