import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:just_cloud_services_flutter_sdk/just_cloud_services_flutter_sdk.dart';
import 'package:just_cloud_services_flutter_sdk/src/config_file.dart';
import 'package:just_cloud_services_flutter_sdk/src/configure.dart';

// What configure writes, kept to compare with: the test suite compiles them,
// and `flutter analyze` checks them.
import 'configured/desktop_options.dart' as desktop;
import 'configured/dev_options.dart' as dev_only;
import 'configured/environments_options.dart' as environments;
import 'configured/just_cloud_options.dart' as configured;
import 'configured/no_production_options.dart' as no_production;
import 'configured/web_options.dart' as web_only;

/// The generated classes, by their goldens.
typedef _Environments = environments.DefaultJustCloudOptions;
typedef _DevOnly = dev_only.DefaultJustCloudOptions;
typedef _NoProduction = no_production.DefaultJustCloudOptions;

/// Two Android apps, one iOS, one web.
const _fixture = 'test/configured/just_cloud_services.json';

/// The same project's dev environment: two Android apps, one web.
const _devFixture = 'test/configured/just_cloud_services.dev.json';

/// Its uat environment: one iOS app, one macOS, and no Google client.
const _uatFixture = 'test/configured/just_cloud_services.uat.json';

const _android = 'skyline-sprint:android:7f3k2m9q1x';
const _beta = 'skyline-sprint:android:b2n8v4c6x0';
const _ios = 'skyline-sprint:ios:q8c2v6n4zp';

const _devAndroid = 'skyline-sprint--dev:android:d3v8k2m9q1';
const _devBeta = 'skyline-sprint--dev:android:d3vb2n8v4c';
const _devWeb = 'skyline-sprint--dev:web:d3vm3x9k2b';
const _uatIos = 'skyline-sprint--uat:ios:u4tq8c2v6n';
const _uatMac = 'skyline-sprint--uat:macos:u4tk4j8h2g';

/// `JUST_CLOUD_UPDATE_GOLDENS=1 flutter test` writes the goldens anew.
final _update = Platform.environment['JUST_CLOUD_UPDATE_GOLDENS'] == '1';

void _golden(String source, String path) {
  final file = File(path);
  if (_update) file.writeAsStringSync(source);
  expect(
    source,
    file.readAsStringSync().replaceAll('\r\n', '\n'),
    reason:
        '$path is what configure wrote before: if the change is meant, '
        'run the tests with JUST_CLOUD_UPDATE_GOLDENS=1.',
  );
}

Map<String, dynamic> _config() =>
    jsonDecode(File(_fixture).readAsStringSync()) as Map<String, dynamic>;

Map<String, dynamic> _dev() =>
    jsonDecode(File(_devFixture).readAsStringSync()) as Map<String, dynamic>;

Map<String, dynamic> _uat() =>
    jsonDecode(File(_uatFixture).readAsStringSync()) as Map<String, dynamic>;

/// [config] as another project's, [project]: its game and app IDs too.
Map<String, dynamic> _moved(Map<String, dynamic> config, String project) {
  final from = config['project'] as String? ?? config['game'] as String;
  String moved(String id) => id.replaceFirst(from, project);
  return {
    ...config,
    'project': project,
    'game': moved(config['game'] as String),
    'apps': [
      for (final app in config['apps'] as List)
        {...app as Map, 'appId': moved(app['appId'] as String)},
    ],
  };
}

/// A project with only desktop apps: no web, Android or iOS.
Map<String, dynamic> _desktop() => {
  'version': 1,
  'game': 'skyline-sprint',
  'playersApi': 'https://players.example.on.aws/',
  'dataApi': 'https://data.example.on.aws/',
  'apps': [
    {
      'appId': 'skyline-sprint:macos:k4j8h2g6f0',
      'platform': 'macos',
      'nickname': 'Skyline Sprint for Mac',
      'bundle': 'com.example.skylinesprint.mac',
      'apiKey': 'jcs_Mac0Mac1Mac2Mac3Mac4Mac5Mac6Mac7',
    },
    {
      'appId': 'skyline-sprint:windows:w1n2d3o4w5',
      'platform': 'windows',
      'nickname': 'Skyline Sprint on Steam',
      'apiKey': 'jcs_Win0Win1Win2Win3Win4Win5Win6Win7',
    },
    {
      'appId': 'skyline-sprint:linux:l1n2u3x4y5',
      'platform': 'linux',
      'nickname': 'Skyline Sprint\non Linux',
      'apiKey': 'jcs_Lnx0Lnx1Lnx2Lnx3Lnx4Lnx5Lnx6Lnx7',
    },
  ],
};

/// A web game only, with an address that needs escaping in Dart.
Map<String, dynamic> _webOnly() => {
  'version': 1,
  'game': 'arcade-classics',
  'playersApi': r'https://players.example/stage$1/',
  'dataApi': "https://data.example/it's/",
  'playersGoogleClientId': '42-web.apps.googleusercontent.com',
  'apps': [
    {
      'appId': 'arcade-classics:web:a1b2c3d4e5',
      'platform': 'web',
      'nickname': r"Arcade's $1 classics",
      'apiKey': 'jcs_Web0Web1Web2Web3Web4Web5Web6Web7',
    },
  ],
};

typedef _Ran = ({int code, String out, String err});

_Ran _run(List<String> args, {required Directory dir}) {
  final out = StringBuffer();
  final err = StringBuffer();
  final code = configure(args, directory: dir.path, out: out, err: err);
  return (code: code, out: '$out', err: '$err');
}

void main() {
  late Directory dir;

  /// A game's folder, with the fixture as its config unless [config].
  void game([Object? config]) {
    File('${dir.path}/just_cloud_services.json').writeAsStringSync(
      config is String ? config : jsonEncode(config ?? _config()),
    );
  }

  /// Another config in the game's folder, as [name].
  void put(String name, Object config) {
    File('${dir.path}/$name')
      ..createSync(recursive: true)
      ..writeAsStringSync(jsonEncode(config));
  }

  File written([String path = 'lib/just_cloud_options.dart']) =>
      File('${dir.path}/$path');

  setUp(() {
    dir = Directory.systemTemp.createTempSync('just_cloud_configure_');
  });

  tearDown(() {
    dir.deleteSync(recursive: true);
    debugDefaultTargetPlatformOverride = null;
  });

  group('configure writes', () {
    test('lib/just_cloud_options.dart, from just_cloud_services.json', () {
      game();
      final ran = _run(['--android', _android], dir: dir);
      expect(ran.err, isEmpty);
      expect(ran.code, 0);
      expect(
        ran.out,
        'Wrote lib/just_cloud_options.dart for skyline-sprint:\n'
        '  android  $_android (Skyline Sprint, com.example.skylinesprint)\n'
        '  ios      $_ios (Skyline Sprint, com.example.skylinesprint)\n'
        '  web      skyline-sprint:web:m3x9k2b7wd (Skyline Sprint on the '
        'web)\n'
        'No app for macos, windows, linux: there, '
        'DefaultJustCloudOptions.currentPlatform throws an UnsupportedError.\n'
        '\n'
        'As the game starts:\n'
        "  import 'just_cloud_options.dart';\n"
        '  JustCloud.initialize(DefaultJustCloudOptions.currentPlatform);\n',
      );
      _golden(
        written().readAsStringSync(),
        'test/configured/just_cloud_options.dart',
      );
    });

    test('elsewhere, from a config elsewhere, with --name=value', () {
      final config = File('${dir.path}/configs/mine.json')
        ..createSync(recursive: true)
        ..writeAsStringSync(jsonEncode(_config()));
      final ran = _run([
        '--config=configs/mine.json',
        '--out',
        'lib/src/cloud.dart',
        '--android=$_beta',
      ], dir: dir);
      expect(ran.err, isEmpty);
      expect(ran.code, 0);
      final source = written('lib/src/cloud.dart').readAsStringSync();
      expect(
        source,
        startsWith(
          '// Written from mine.json by:\n'
          '//   dart run just_cloud_services_flutter_sdk:configure --config '
          'configs/mine.json --out lib/src/cloud.dart --android $_beta\n',
        ),
      );
      expect(source, contains("appId: '$_beta'"));
      expect(ran.out, contains("import 'cloud.dart';"));
      // An absolute --config works from anywhere.
      final again = _run([
        '--config',
        config.absolute.path,
        '--android',
        _android,
      ], dir: dir);
      expect(again.code, 0);
    });

    test('the same options as JustCloudOptions.fromConfig', () {
      expect(
        configured.DefaultJustCloudOptions.android,
        JustCloudOptions.fromConfig(_config(), appId: _android),
      );
      expect(
        configured.DefaultJustCloudOptions.ios,
        JustCloudOptions.fromConfig(_config(), appId: _ios),
      );
      expect(
        configured.DefaultJustCloudOptions.web.apiKey,
        'jcs_2Hf7Jk0Lp5Qr8Ts1Vw4Xy6Zb3Cd9NmRt',
      );
    });

    test('a project with desktop apps only, or a web app only', () {
      final file = ConfigFile.fromJson(_desktop());
      _golden(
        generateOptions(file, pickApps(file, const {})),
        'test/configured/desktop_options.dart',
      );
      final web = ConfigFile.fromJson(_webOnly());
      _golden(
        generateOptions(web, pickApps(web, const {})),
        'test/configured/web_options.dart',
      );
      expect(
        web_only.DefaultJustCloudOptions.web,
        JustCloudOptions.fromConfig(
          _webOnly(),
          platform: JustCloudPlatform.web,
        ),
      );
      expect(
        web_only.DefaultJustCloudOptions.web.playersApi,
        r'https://players.example/stage$1/',
      );
      expect(
        web_only.DefaultJustCloudOptions.web.dataApi,
        "https://data.example/it's/",
      );
    });
  });

  group('configure writes, with environments', () {
    test('one file for every config here, each environment with its apps', () {
      game();
      put('just_cloud_services.dev.json', _dev());
      put('just_cloud_services.uat.json', _uat());
      // Not configs: never read.
      put('just_cloud_services.json.bak', 'old');
      put('just_cloud_services..json', 'none');
      put('settings.json', 'other');
      final ran = _run([
        '--android',
        _android,
        '--android',
        _devBeta,
      ], dir: dir);
      expect(ran.err, isEmpty);
      expect(ran.code, 0);
      expect(
        ran.out,
        'Wrote lib/just_cloud_options.dart for skyline-sprint, in production, '
        'dev and uat:\n'
        'production, from just_cloud_services.json:\n'
        '  android  $_android (Skyline Sprint, com.example.skylinesprint)\n'
        '  ios      $_ios (Skyline Sprint, com.example.skylinesprint)\n'
        '  web      skyline-sprint:web:m3x9k2b7wd (Skyline Sprint on the '
        'web)\n'
        '  No app for macos, windows, linux.\n'
        'dev, from just_cloud_services.dev.json:\n'
        '  android  $_devBeta (Skyline Sprint (dev, beta), '
        'com.example.skylinesprint.devbeta)\n'
        '  web      $_devWeb (Skyline Sprint on the web (dev))\n'
        '  No app for ios, macos, windows, linux.\n'
        'uat, from just_cloud_services.uat.json:\n'
        '  ios      $_uatIos (Skyline Sprint (uat), '
        'com.example.skylinesprint.uat)\n'
        '  macos    $_uatMac (Skyline Sprint for Mac (uat), '
        'com.example.skylinesprint.uat.mac)\n'
        '  No app for android, web, windows, linux.\n'
        'Where an environment has no app, '
        'DefaultJustCloudOptions.currentPlatform throws an UnsupportedError.\n'
        '\n'
        'As the game starts:\n'
        "  import 'just_cloud_options.dart';\n"
        '  JustCloud.initialize(DefaultJustCloudOptions.currentPlatform);\n'
        'Build with --dart-define=JUST_CLOUD_ENV=<environment> for dev or uat, '
        'and without it for production.\n',
      );
      _golden(
        written().readAsStringSync(),
        'test/configured/environments_options.dart',
      );
    });

    test('the same options as JustCloudOptions.fromConfig, in each', () {
      expect(_Environments.environments, ['production', 'dev', 'uat']);
      expect(
        _Environments.android,
        JustCloudOptions.fromConfig(_config(), appId: _android),
      );
      expect(_Environments.android.environment, 'production');
      expect(
        _Environments.devAndroid,
        JustCloudOptions.fromConfig(_dev(), appId: _devBeta),
      );
      expect(
        _Environments.devWeb,
        JustCloudOptions.fromConfig(_dev(), platform: JustCloudPlatform.web),
      );
      expect(_Environments.devWeb.game, 'skyline-sprint--dev');
      expect(_Environments.devWeb.environment, 'dev');
      expect(
        _Environments.uatIos,
        JustCloudOptions.fromConfig(_uat(), platform: JustCloudPlatform.ios),
      );
      expect(
        _Environments.uatMacos,
        JustCloudOptions.fromConfig(_uat(), appId: _uatMac),
      );
      expect(_Environments.uatMacos.playersGoogleClientId, isNull);
    });

    test('only a dev config', () {
      put('just_cloud_services.dev.json', _dev());
      final ran = _run(['--android', _devAndroid], dir: dir);
      expect(ran.err, isEmpty);
      expect(ran.code, 0);
      expect(
        ran.out,
        'Wrote lib/just_cloud_options.dart for skyline-sprint, in dev:\n'
        'dev, from just_cloud_services.dev.json:\n'
        '  android  $_devAndroid (Skyline Sprint (dev), '
        'com.example.skylinesprint.dev)\n'
        '  web      $_devWeb (Skyline Sprint on the web (dev))\n'
        '  No app for ios, macos, windows, linux.\n'
        'Where an environment has no app, '
        'DefaultJustCloudOptions.currentPlatform throws an UnsupportedError.\n'
        '\n'
        'As the game starts:\n'
        "  import 'just_cloud_options.dart';\n"
        '  JustCloud.initialize(DefaultJustCloudOptions.currentPlatform);\n'
        'With no production config here, it takes dev\'s, with or without '
        '--dart-define=JUST_CLOUD_ENV=dev.\n',
      );
      _golden(written().readAsStringSync(), 'test/configured/dev_options.dart');
      expect(
        dev_only.DefaultJustCloudOptions.devAndroid,
        JustCloudOptions.fromConfig(_dev(), appId: _devAndroid),
      );
    });

    test('several environments, and no production', () {
      put('just_cloud_services.uat.json', _uat());
      put('just_cloud_services.dev.json', _dev());
      final ran = _run(['--android=$_devAndroid'], dir: dir);
      expect(ran.err, isEmpty);
      expect(ran.code, 0);
      expect(
        ran.out,
        allOf(
          startsWith(
            'Wrote lib/just_cloud_options.dart for skyline-sprint, in dev '
            'and uat:\n'
            'dev, from just_cloud_services.dev.json:\n',
          ),
          endsWith(
            'Build with --dart-define=JUST_CLOUD_ENV=<environment> for dev or '
            'uat: with no production config here, it needs one.\n',
          ),
        ),
      );
      _golden(
        written().readAsStringSync(),
        'test/configured/no_production_options.dart',
      );
    });

    test('--config, once for each config to read', () {
      put('just_cloud_services.uat.json', _uat()); // not given: not read
      put('configs/prod.json', _config());
      put('configs/dev.json', _dev());
      final ran = _run([
        '--config',
        'configs/dev.json',
        '--config=configs/prod.json',
        '--android',
        _devAndroid,
        '--android',
        _beta,
      ], dir: dir);
      expect(ran.err, isEmpty);
      expect(ran.code, 0);
      final source = written().readAsStringSync();
      expect(
        source,
        startsWith(
          '// Written from prod.json and dev.json by:\n'
          '//   dart run just_cloud_services_flutter_sdk:configure --config '
          'configs/dev.json --config configs/prod.json --android '
          '$_devAndroid --android $_beta\n',
        ),
      );
      expect(
        source,
        contains(
          "static const List<String> environments = ['production', 'dev'];",
        ),
      );
      expect(source, contains("appId: '$_beta'"));
      expect(source, contains("appId: '$_devAndroid'"));
      expect(
        ran.out,
        startsWith(
          'Wrote lib/just_cloud_options.dart for skyline-sprint, in '
          'production and dev:\n'
          'production, from prod.json:\n',
        ),
      );
    });

    test('a long environment list, as dart format puts it', () {
      final file = ConfigFile.fromJson(_config());
      EnvironmentOptions web(String name) {
        final config = ConfigFile.fromJson({
          ..._dev(),
          'environment': name,
          'game': 'skyline-sprint--$name',
          'apps': [
            {
              'appId': 'skyline-sprint--$name:web:a1b2c3d4e5',
              'platform': 'web',
              'apiKey': 'jcs_DvW0DvW1DvW2DvW3DvW4DvW5DvW6DvW7',
            },
          ],
        });
        return EnvironmentOptions(config, pickApps(config, const {}));
      }

      final source = generateEnvironments([
        EnvironmentOptions(
          file,
          pickApps(file, const {JustCloudPlatform.android: _android}),
        ),
        for (final name in ['alphaalphaal', 'betabetabeta', 'gammagamma12'])
          web(name),
      ]);
      expect(
        source,
        contains(
          '  static const List<String> environments = [\n'
          "    'production',\n"
          "    'alphaalphaal',\n"
          "    'betabetabeta',\n"
          "    'gammagamma12',\n"
          '  ];\n',
        ),
      );
    });
  });

  group('DefaultJustCloudOptions.currentPlatform', () {
    Matcher unsupported(
      String game,
      String platform, [
      String config = 'just_cloud_services.json',
    ]) => throwsA(
      isA<UnsupportedError>().having(
        (e) => e.message,
        'message',
        '$game has no $platform app in $config: add one in '
            'the project\'s settings in the dashboard, download the config '
            'again, and run '
            '`dart run just_cloud_services_flutter_sdk:configure`.',
      ),
    );

    Matcher noEnvironment(String name, String there) => throwsA(
      isA<UnsupportedError>().having(
        (e) => e.message,
        'message',
        'skyline-sprint has no options here for "$name", only for $there: '
            'download just_cloud_services.$name.json from the project\'s '
            'settings in the dashboard, with $name chosen, and run '
            '`dart run just_cloud_services_flutter_sdk:configure`.',
      ),
    );

    test('the environment JUST_CLOUD_ENV names, production without it', () {
      // `flutter test` runs without --dart-define=JUST_CLOUD_ENV (so
      // cloudEnvironment is empty); with JUST_CLOUD_ENV=dev, it's dev's.
      debugDefaultTargetPlatformOverride = TargetPlatform.android;
      expect(_Environments.currentPlatform, switch (cloudEnvironment) {
        '' => _Environments.android,
        'dev' => _Environments.devAndroid,
        final other => fail('Run with JUST_CLOUD_ENV=dev, not $other.'),
      });
      expect(
        _Environments.currentPlatform,
        _Environments.forEnvironment(
          cloudEnvironment.isEmpty ? 'production' : cloudEnvironment,
        ),
      );
      if (cloudEnvironment == 'dev') {
        // A build for dev never takes production's options instead.
        expect(
          () => configured.DefaultJustCloudOptions.currentPlatform,
          noEnvironment('dev', 'production'),
        );
        expect(_NoProduction.currentPlatform, _NoProduction.devAndroid);
      }
    });

    test('forEnvironment: each environment\'s app for the platform', () {
      debugDefaultTargetPlatformOverride = TargetPlatform.android;
      expect(_Environments.forEnvironment('production').appId, _android);
      expect(_Environments.forEnvironment('dev').appId, _devBeta);
      expect(
        () => _Environments.forEnvironment('uat'),
        unsupported(
          'skyline-sprint--uat',
          'android',
          'just_cloud_services.uat.json',
        ),
      );
      debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
      expect(_Environments.forEnvironment('production').appId, _ios);
      expect(_Environments.forEnvironment('uat').appId, _uatIos);
      expect(
        () => _Environments.forEnvironment('dev'),
        unsupported(
          'skyline-sprint--dev',
          'iOS',
          'just_cloud_services.dev.json',
        ),
      );
      debugDefaultTargetPlatformOverride = TargetPlatform.macOS;
      expect(_Environments.forEnvironment('uat'), _Environments.uatMacos);
      expect(
        () => _Environments.forEnvironment('production'),
        unsupported('skyline-sprint', 'macOS'),
      );
    });

    test('forEnvironment: one with no options here names those there are', () {
      expect(
        () => environments.DefaultJustCloudOptions.forEnvironment('staging'),
        noEnvironment('staging', 'production, dev and uat'),
      );
      expect(
        () => environments.DefaultJustCloudOptions.forEnvironment('Dev'),
        noEnvironment('Dev', 'production, dev and uat'),
      );
      // One production config: the same, with production only.
      expect(configured.DefaultJustCloudOptions.environments, ['production']);
      expect(
        () => configured.DefaultJustCloudOptions.forEnvironment('dev'),
        noEnvironment('dev', 'production'),
      );
      debugDefaultTargetPlatformOverride = TargetPlatform.android;
      expect(
        configured.DefaultJustCloudOptions.forEnvironment('production'),
        configured.DefaultJustCloudOptions.android,
      );
    });

    test('only a dev config: dev\'s, without JUST_CLOUD_ENV too', () {
      debugDefaultTargetPlatformOverride = TargetPlatform.android;
      expect(_DevOnly.environments, ['dev']);
      if (cloudEnvironment.isEmpty || cloudEnvironment == 'dev') {
        expect(_DevOnly.currentPlatform, _DevOnly.devAndroid);
      }
      expect(_DevOnly.forEnvironment('dev').appId, _devAndroid);
      expect(
        () => _DevOnly.forEnvironment('production'),
        noEnvironment('production', 'dev'),
      );
    });

    test('several environments, and no production: JUST_CLOUD_ENV says', () {
      debugDefaultTargetPlatformOverride = TargetPlatform.android;
      expect(_NoProduction.environments, ['dev', 'uat']);
      if (cloudEnvironment.isEmpty) {
        expect(
          () => _NoProduction.currentPlatform,
          throwsA(
            isA<UnsupportedError>().having(
              (e) => e.message,
              'message',
              'skyline-sprint has options here for dev and uat, and none for '
                  'production: choose one as the game is built, with '
                  '--dart-define=JUST_CLOUD_ENV=dev, say.',
            ),
          ),
        );
      }
      expect(_NoProduction.forEnvironment('dev').appId, _devAndroid);
      debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
      expect(_NoProduction.forEnvironment('uat').appId, _uatIos);
    });

    test('each platform\'s app, or an UnsupportedError', () {
      // (The web's branch, kIsWeb, can't run here.)
      debugDefaultTargetPlatformOverride = TargetPlatform.android;
      expect(
        configured.DefaultJustCloudOptions.currentPlatform.appId,
        _android,
      );
      debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
      expect(configured.DefaultJustCloudOptions.currentPlatform.appId, _ios);
      for (final platform in [
        TargetPlatform.macOS,
        TargetPlatform.windows,
        TargetPlatform.linux,
        TargetPlatform.fuchsia,
      ]) {
        debugDefaultTargetPlatformOverride = platform;
        expect(
          () => configured.DefaultJustCloudOptions.currentPlatform,
          unsupported('skyline-sprint', platform.name),
        );
      }
    });

    test('desktop apps only', () {
      for (final (platform, appId) in [
        (TargetPlatform.macOS, 'skyline-sprint:macos:k4j8h2g6f0'),
        (TargetPlatform.windows, 'skyline-sprint:windows:w1n2d3o4w5'),
        (TargetPlatform.linux, 'skyline-sprint:linux:l1n2u3x4y5'),
      ]) {
        debugDefaultTargetPlatformOverride = platform;
        expect(desktop.DefaultJustCloudOptions.currentPlatform.appId, appId);
      }
      for (final platform in [TargetPlatform.android, TargetPlatform.iOS]) {
        debugDefaultTargetPlatformOverride = platform;
        expect(
          () => desktop.DefaultJustCloudOptions.currentPlatform,
          unsupported('skyline-sprint', platform.name),
        );
      }
    });

    test('a web app only', () {
      for (final platform in TargetPlatform.values) {
        debugDefaultTargetPlatformOverride = platform;
        expect(
          () => web_only.DefaultJustCloudOptions.currentPlatform,
          unsupported('arcade-classics', platform.name),
        );
      }
    });
  });

  group('configure refuses', () {
    void refused(_Ran ran, int code, String err) {
      expect(ran.code, code);
      expect(ran.err, err);
      expect(ran.out, isEmpty);
      expect(written().existsSync(), isFalse);
    }

    test('several apps on a platform, without its option', () {
      game();
      refused(
        _run(const [], dir: dir),
        64,
        'skyline-sprint has 2 android apps. Choose the one this game is with '
        '--android <appId>:\n'
        '  $_android (Skyline Sprint, com.example.skylinesprint)\n'
        '  $_beta (Skyline Sprint (beta), com.example.skylinesprint.beta)\n'
        'Run with --help to see its options.\n',
      );
    });

    test('an option naming an app that isn\'t the platform\'s', () {
      game();
      refused(
        _run(['--android', _ios], dir: dir),
        64,
        '--android takes an app for android, and $_ios is for ios.\n'
        'Run with --help to see its options.\n',
      );
      refused(
        _run(['--android', 'skyline-sprint:android:zzzzzzzzzz'], dir: dir),
        64,
        '--android skyline-sprint:android:zzzzzzzzzz isn\'t one of '
        'skyline-sprint\'s android apps:\n'
        '  $_android (Skyline Sprint, com.example.skylinesprint)\n'
        '  $_beta (Skyline Sprint (beta), com.example.skylinesprint.beta)\n'
        'Run with --help to see its options.\n',
      );
      refused(
        _run([
          '--android',
          _android,
          '--linux',
          'skyline-sprint:linux:aaaaaaaaaa',
        ], dir: dir),
        64,
        '--linux skyline-sprint:linux:aaaaaaaaaa: skyline-sprint has no '
        'linux app.\n'
        'Run with --help to see its options.\n',
      );
    });

    test('no config, or one that isn\'t JSON', () {
      final ran = _run(const [], dir: dir);
      expect(ran.code, 66);
      expect(
        ran.err,
        startsWith('There\'s no just_cloud_services.json here ('),
      );
      expect(ran.err, contains('or give its path with --config.'));
      game('{"version": 1,');
      final bad = _run(const [], dir: dir);
      expect(bad.code, 65);
      expect(
        bad.err,
        allOf(
          startsWith('just_cloud_services.json isn\'t JSON ('),
          endsWith(
            'Download it again from the project\'s settings in the '
            'dashboard.\n',
          ),
        ),
      );
    });

    test('a config of another version', () {
      game(_config()..['version'] = 2);
      refused(
        _run(const [], dir: dir),
        65,
        'just_cloud_services.json can\'t be used. The config is version 2, '
        'and this SDK reads version 1: update '
        'just_cloud_services_flutter_sdk.\n',
      );
    });

    test('a config with fields wrong, all of them at once', () {
      final config = _config()..remove('playersApi');
      ((config['apps'] as List)[3] as Map).remove('apiKey');
      game(config);
      refused(
        _run(const [], dir: dir),
        65,
        'just_cloud_services.json can\'t be used. The config has 2 '
        'problems:\n'
        '- The config has no "playersApi".\n'
        '- apps[3] has no "apiKey".\n',
      );
    });

    test('a project with no apps yet', () {
      game(_config()..['apps'] = []);
      refused(
        _run(const [], dir: dir),
        65,
        'skyline-sprint has no apps yet. Add the game\'s apps (its Android '
        'package, iOS bundle or web addresses) in the project\'s settings in '
        'the dashboard, then download the config again.\n',
      );
    });

    test('configs of more than one project', () {
      game();
      put('just_cloud_services.dev.json', _moved(_dev(), 'dustline'));
      refused(
        _run(const [], dir: dir),
        65,
        'The configs are for more than one project:\n'
        '  just_cloud_services.json      skyline-sprint, production\n'
        '  just_cloud_services.dev.json  dustline, dev\n'
        'Keep one project\'s configs beside pubspec.yaml, or choose which to '
        'read with --config.\n',
      );
    });

    test('two configs for one environment', () {
      game();
      put('just_cloud_services.old.json', _config());
      put('just_cloud_services.dev.json', _dev());
      put('just_cloud_services.dev2.json', _dev());
      put('just_cloud_services.dev3.json', _dev());
      refused(
        _run(['--android', _android, '--android', _devAndroid], dir: dir),
        65,
        'just_cloud_services.json and just_cloud_services.old.json are both '
        'skyline-sprint\'s production config: keep one, or choose which to '
        'read with --config.\n'
        'just_cloud_services.dev.json, just_cloud_services.dev2.json and '
        'just_cloud_services.dev3.json are all skyline-sprint\'s dev config: '
        'keep one, or choose which to read with --config.\n',
      );
    });

    test('an app ID of no config\'s game, or two for one environment', () {
      game();
      put('just_cloud_services.dev.json', _dev());
      refused(
        _run([
          '--android',
          _android,
          '--android',
          'dustline:android:7f3k2m9q1x',
        ], dir: dir),
        64,
        '--android dustline:android:7f3k2m9q1x isn\'t an app of '
        'skyline-sprint or skyline-sprint--dev: an app ID starts with its '
        'environment\'s game.\n'
        'Run with --help to see its options.\n',
      );
      refused(
        _run([
          '--android',
          _devAndroid,
          '--android',
          _android,
          '--android',
          _devBeta,
        ], dir: dir),
        64,
        '--android is given twice for skyline-sprint--dev.\n'
        'Run with --help to see its options.\n',
      );
      refused(
        _run(['--config', _fixture, '--config', _fixture], dir: dir),
        64,
        '--config $_fixture is given twice.\n'
        'Run with --help to see its options.\n',
      );
    });

    test('several apps on a platform in an environment, without its option', () {
      game();
      put('just_cloud_services.dev.json', _dev());
      refused(
        _run(['--android', _android], dir: dir),
        64,
        'skyline-sprint--dev has 2 android apps. Choose the one this game is '
        'with --android <appId>:\n'
        '  $_devAndroid (Skyline Sprint (dev), com.example.skylinesprint.dev)\n'
        '  $_devBeta (Skyline Sprint (dev, beta), '
        'com.example.skylinesprint.devbeta)\n'
        'Run with --help to see its options.\n',
      );
      // Choosing the other environment's app for it is no choice.
      refused(
        _run(['--android', _android, '--android', _ios], dir: dir),
        64,
        '--android is given twice for skyline-sprint.\n'
        'Run with --help to see its options.\n',
      );
    });

    test(
      'an environment with no apps yet, or a config that can\'t be used',
      () {
        game();
        put('just_cloud_services.dev.json', _dev()..['apps'] = []);
        refused(
          _run(['--android', _android], dir: dir),
          65,
          'skyline-sprint--dev has no apps yet. Add the game\'s apps (its '
          'Android package, iOS bundle or web addresses) in the project\'s '
          'settings in the dashboard, then download the config again.\n',
        );
        put(
          'just_cloud_services.dev.json',
          _dev()..['game'] = 'skyline-sprint',
        );
        put('just_cloud_services.uat.json', '{"version": 1,');
        refused(
          _run(['--android', _android], dir: dir),
          65,
          'just_cloud_services.dev.json can\'t be used. The config has 4 '
          'problems:\n'
          '- The config\'s "game" is "skyline-sprint", not '
          '"skyline-sprint--dev": an environment\'s game is its project\'s ID, '
          '"--" and its name.\n'
          '- apps[0] ($_devAndroid) isn\'t one of skyline-sprint\'s apps.\n'
          '- apps[1] ($_devBeta) isn\'t one of skyline-sprint\'s apps.\n'
          '- apps[2] ($_devWeb) isn\'t one of skyline-sprint\'s apps.\n'
          'just_cloud_services.uat.json can\'t be used. The config isn\'t a '
          'JSON object: download just_cloud_services.json again from the '
          'project\'s settings in the dashboard.\n',
        );
        // Every config's problems at once; the exit code is the first's.
        final missing = _run([
          '--config',
          'just_cloud_services.qa.json',
          '--config',
          'just_cloud_services.dev.json',
        ], dir: dir);
        expect(missing.code, 66);
        expect(
          missing.err,
          startsWith('There\'s no just_cloud_services.qa.json here ('),
        );
        expect(
          missing.err,
          contains(
            '\njust_cloud_services.dev.json can\'t be used. The config has 4 '
            'problems:\n',
          ),
        );
      },
    );

    test('options it doesn\'t take', () {
      game();
      for (final (args, problem) in [
        (['--platform', 'android'], 'There\'s no option --platform.'),
        (['--android'], '--android needs a value.'),
        (['--android', '--ios', _ios], '--android needs a value.'),
        (['--out='], '--out needs a value.'),
        (['--out', 'a.dart', '--out=b.dart'], '--out is given twice.'),
        (['--ios', _ios, '--ios', _ios], '--ios is given twice.'),
        (['android'], 'What is "android"? It takes only options.'),
      ]) {
        refused(
          _run(args, dir: dir),
          64,
          '$problem\nRun with --help to see its options.\n',
        );
      }
    });

    test('an out it can\'t write', () {
      game();
      Directory(
        '${dir.path}/lib/just_cloud_options.dart',
      ).createSync(recursive: true);
      final ran = _run(['--android', _android], dir: dir);
      expect(ran.code, 74);
      expect(
        ran.err,
        startsWith('Couldn\'t write lib/just_cloud_options.dart: '),
      );
    });
  });

  test('--help says how', () {
    final ran = _run(['--help'], dir: dir);
    expect(ran.code, 0);
    expect(ran.out, configureUsage);
    expect(
      ran.out,
      allOf(
        contains('dart run just_cloud_services_flutter_sdk:configure'),
        contains(
          'JustCloud.initialize(DefaultJustCloudOptions.currentPlatform)',
        ),
        contains('--android <appId>'),
      ),
    );
  });

  test('configure is pure Dart: nothing it imports is Flutter\'s', () {
    final seen = <String>{};
    final waiting = ['bin/configure.dart'];
    final directive = RegExp(
      // Directives start their line; text in strings is indented.
      r'''^(?:import|export)\s+['"]([^'"]+)['"]''',
      multiLine: true,
    );
    while (waiting.isNotEmpty) {
      final path = waiting.removeLast().replaceAll(r'\', '/');
      if (!seen.add(path)) continue;
      for (final match in directive.allMatches(File(path).readAsStringSync())) {
        final uri = match.group(1)!;
        const own = 'package:just_cloud_services_flutter_sdk/';
        if (uri.startsWith('dart:')) {
          expect(uri, isNot('dart:ui'), reason: path);
        } else if (uri.startsWith(own)) {
          waiting.add('lib/${uri.substring(own.length)}');
        } else if (uri.startsWith('package:')) {
          fail('$path imports $uri: configure runs with plain Dart.');
        } else {
          waiting.add(Uri.parse(path).resolve(uri).path);
        }
      }
    }
    expect(seen, {
      'bin/configure.dart',
      'lib/src/configure.dart',
      'lib/src/config_file.dart',
      'lib/src/address.dart',
    });
  });
}
