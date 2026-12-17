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
import 'configured/just_cloud_options.dart' as configured;
import 'configured/web_options.dart' as web_only;

/// Two Android apps, one iOS, one web.
const _fixture = 'test/configured/just_cloud_services.json';

const _android = 'skyline-sprint:android:7f3k2m9q1x';
const _beta = 'skyline-sprint:android:b2n8v4c6x0';
const _ios = 'skyline-sprint:ios:q8c2v6n4zp';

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

  group('DefaultJustCloudOptions.currentPlatform', () {
    Matcher unsupported(String game, String platform) => throwsA(
      isA<UnsupportedError>().having(
        (e) => e.message,
        'message',
        '$game has no $platform app in just_cloud_services.json: add one in '
            'the project\'s settings in the dashboard, download the config '
            'again, and run '
            '`dart run just_cloud_services_flutter_sdk:configure`.',
      ),
    );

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
    });
  });
}
