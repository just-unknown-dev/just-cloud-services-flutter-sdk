import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:just_cloud_services_flutter_sdk/just_cloud_services_flutter_sdk.dart';
import 'package:just_cloud_services_flutter_sdk/src/app_identity.dart';
import 'package:just_cloud_services_flutter_sdk/src/config_file.dart';

import 'fake_players.dart';

/// The fixture `configure` reads: two Android apps, one iOS, one web.
Map<String, dynamic> _config() =>
    jsonDecode(
          File('test/configured/just_cloud_services.json').readAsStringSync(),
        )
        as Map<String, dynamic>;

const _android = 'skyline-sprint:android:7f3k2m9q1x';
const _beta = 'skyline-sprint:android:b2n8v4c6x0';
const _ios = 'skyline-sprint:ios:q8c2v6n4zp';
const _web = 'skyline-sprint:web:m3x9k2b7wd';

const _key = 'jcs_4Kq9xT2mVb7Lw3Np8Rz5Hc6Jd1Fg0YsA';

Matcher _formatError(Object message) => throwsA(
  isA<FormatException>().having((e) => e.message, 'message', message),
);

void main() {
  // Off Android, iOS and macOS: a key goes alone, with nothing to read.
  setUp(() => debugPlatform = JustCloudPlatform.windows);
  tearDown(() {
    JustCloud.reset();
    debugResetAppIdentity();
  });

  group('JustCloudOptions', () {
    test('a const constructor, with value equality', () {
      const a = JustCloudOptions(game: 'dustline', apiKey: _key);
      const b = JustCloudOptions(game: 'dustline', apiKey: _key);
      expect(a, b);
      expect(a.hashCode, b.hashCode);
      expect(a, isNot(const JustCloudOptions(game: 'dustline')));
      expect(a.playersApi, isNull);
      expect(a.appId, isNull);
      expect(
        const JustCloudOptions(game: 'dustline', appId: 'x').toString(),
        'JustCloudOptions(game: dustline, appId: x)',
      );
    });

    test('fromConfig: the app with the ID given', () {
      final options = JustCloudOptions.fromConfig(_config(), appId: _beta);
      expect(
        options,
        const JustCloudOptions(
          game: 'skyline-sprint',
          playersApi: 'https://players.example.on.aws/',
          dataApi: 'https://data.example.on.aws/',
          playersGoogleClientId: '1234-abc.apps.googleusercontent.com',
          appId: _beta,
          apiKey: 'jcs_7Tg3Hy8Uj2Ki9Ol4Pz6Xc1Vb5Nm0QaBc',
        ),
      );
    });

    test('fromConfig: the only app of the platform given, or running', () {
      expect(
        JustCloudOptions.fromConfig(
          _config(),
          platform: JustCloudPlatform.ios,
        ).appId,
        _ios,
      );
      debugPlatform = JustCloudPlatform.web;
      expect(JustCloudOptions.fromConfig(_config()).appId, _web);
      expect(
        JustCloudOptions.fromConfig(
          _config(),
          appId: _android,
          platform: JustCloudPlatform.android,
        ).apiKey,
        _key,
      );
    });

    test('fromConfig: several apps on the platform need the appId', () {
      expect(
        () => JustCloudOptions.fromConfig(
          _config(),
          platform: JustCloudPlatform.android,
        ),
        throwsA(
          isA<ArgumentError>().having(
            (e) => e.message,
            'message',
            allOf(
              contains('skyline-sprint has 2 android apps'),
              contains(_android),
              contains(_beta),
              contains('give fromConfig the appId'),
            ),
          ),
        ),
      );
    });

    test('fromConfig: a platform with no app is an UnsupportedError', () {
      expect(
        () => JustCloudOptions.fromConfig(
          _config(),
          platform: JustCloudPlatform.windows,
        ),
        throwsA(
          isA<UnsupportedError>().having(
            (e) => e.message,
            'message',
            startsWith('skyline-sprint has no windows app in its config'),
          ),
        ),
      );
    });

    test('fromConfig: an appId not in the config, or not the platform\'s', () {
      expect(
        () => JustCloudOptions.fromConfig(
          _config(),
          appId: 'skyline-sprint:linux:aaaaaaaaaa',
        ),
        throwsA(
          isA<ArgumentError>()
              .having((e) => e.name, 'name', 'appId')
              .having(
                (e) => e.message,
                'message',
                contains('isn\'t one of the config\'s apps'),
              ),
        ),
      );
      expect(
        () => JustCloudOptions.fromConfig(
          _config(),
          appId: _ios,
          platform: JustCloudPlatform.android,
        ),
        throwsA(
          isA<ArgumentError>().having(
            (e) => e.message,
            'message',
            'is an app for ios, not android',
          ),
        ),
      );
    });

    test('fromConfig: only version 1', () {
      expect(
        () => JustCloudOptions.fromConfig(_config()..['version'] = 2),
        _formatError(
          'The config is version 2, and this SDK reads version 1: update '
          'just_cloud_services_flutter_sdk.',
        ),
      );
      expect(
        () => JustCloudOptions.fromConfig(_config()..remove('version')),
        _formatError('The config has no "version": download it again.'),
      );
      expect(
        () => JustCloudOptions.fromConfig(_config()..['version'] = '1'),
        _formatError(
          'The config\'s "version" is "1", not 1: download it again.',
        ),
      );
    });

    test('fromConfig: every problem with the fields, at once', () {
      final config = _config()
        ..['game'] = 'Skyline Sprint'
        ..['playersApi'] = 'ftp://players.example/'
        ..remove('dataApi')
        ..['playersGoogleClientId'] = 7;
      final apps = config['apps'] as List;
      (apps[0] as Map)['apiKey'] = 'jcs_short';
      (apps[1] as Map).remove('platform');
      (apps[2] as Map)['platform'] = 'tvos';
      apps.add('an app');
      expect(
        () => JustCloudOptions.fromConfig(config),
        _formatError(
          'The config has 8 problems:\n'
          '- The config\'s "game" is "Skyline Sprint": a project ID is 3 to 40 '
          'lowercase letters, digits and "-", starting with a letter or '
          'digit.\n'
          '- The config\'s "playersApi" is "ftp://players.example/": an '
          'https:// address (http only to localhost, for testing).\n'
          '- The config has no "dataApi".\n'
          '- The config\'s "playersGoogleClientId" is 7, not text.\n'
          '- apps[0] ($_android) has an "apiKey" that isn\'t one: "jcs_" and '
          'letters and digits.\n'
          '- apps[1] has no "platform".\n'
          '- apps[2]\'s "platform" is "tvos": one of android, ios, macos, '
          'web, windows, linux.\n'
          '- apps[4] is "an app", not an object.',
        ),
      );
    });

    test('fromConfig: http only to this computer', () {
      expect(
        () => JustCloudOptions.fromConfig(
          _config()..['dataApi'] = 'http://data.example/',
        ),
        _formatError(
          'The config has a problem: The config\'s "dataApi" is '
          '"http://data.example/": an https:// address (http only to '
          'localhost, for testing).',
        ),
      );
      for (final local in [
        'http://localhost:8080/',
        'http://127.0.0.1:3000/',
        'http://[::1]:3000/',
        'http://10.0.2.2:3000/',
      ]) {
        final options = JustCloudOptions.fromConfig(
          _config()..['dataApi'] = local,
          appId: _android,
        );
        expect(options.dataApi, local);
      }
    });

    test('fromConfig: app IDs that don\'t match their game or platform', () {
      final config = _config();
      final apps = config['apps'] as List;
      (apps[0] as Map)['appId'] = 'other-game:android:7f3k2m9q1x';
      (apps[1] as Map)['appId'] = 'skyline-sprint:ios:b2n8v4c6x0';
      apps
        ..[3] = {...apps[2] as Map}
        ..add({...apps[2] as Map, 'appId': 'skyline-sprint:ios'});
      expect(
        () => JustCloudOptions.fromConfig(config),
        _formatError(
          'The config has 4 problems:\n'
          '- apps[0] (other-game:android:7f3k2m9q1x) isn\'t one of '
          'skyline-sprint\'s apps.\n'
          '- apps[1] (skyline-sprint:ios:b2n8v4c6x0) says its platform is '
          '"android", and its ID "ios".\n'
          '- apps[3] ($_ios) is listed twice.\n'
          '- apps[4]\'s "appId" is "skyline-sprint:ios": one like '
          '"skyline-sprint:ios:7f3k2m9q1x".',
        ),
      );
    });

    test('fromConfig: fields it doesn\'t know are skipped', () {
      final config = _config()..['playIntegrityProject'] = 1234;
      ((config['apps'] as List)[2] as Map)['teamId'] = 'ABCDE12345';
      expect(
        JustCloudOptions.fromConfig(config, appId: _ios).apiKey,
        'jcs_9Wn2Bv5Xc8Mz1Lq4Kt7Rp3Hs6Dj0GfHk',
      );
      // And no Google client: none in the options.
      expect(
        JustCloudOptions.fromConfig(
          _config()..remove('playersGoogleClientId'),
          appId: _ios,
        ).playersGoogleClientId,
        isNull,
      );
    });

    test('fromConfig: not an object', () {
      expect(
        () => JustCloudOptions.fromConfig({'version': 1, 'apps': 'none'}),
        throwsA(
          isA<FormatException>().having(
            (e) => e.message,
            'message',
            contains('The config\'s "apps" is "none", not a list.'),
          ),
        ),
      );
    });
  });

  group('environments', () {
    /// The fixture's dev environment: two Android apps, one web.
    Map<String, dynamic> dev() =>
        jsonDecode(
              File(
                'test/configured/just_cloud_services.dev.json',
              ).readAsStringSync(),
            )
            as Map<String, dynamic>;

    test('JustCloudOptions: production unless given, and in equality', () {
      const production = JustCloudOptions(game: 'dustline', apiKey: _key);
      expect(production.environment, 'production');
      expect(
        production,
        const JustCloudOptions(
          game: 'dustline',
          environment: 'production',
          apiKey: _key,
        ),
      );
      const dev = JustCloudOptions(
        game: 'dustline',
        environment: 'dev',
        apiKey: _key,
      );
      expect(dev, isNot(production));
      expect(
        dev,
        const JustCloudOptions(
          game: 'dustline',
          environment: 'dev',
          apiKey: _key,
        ),
      );
      expect(
        dev.hashCode,
        const JustCloudOptions(
          game: 'dustline',
          environment: 'dev',
          apiKey: _key,
        ).hashCode,
      );
      expect(
        const JustCloudOptions(
          game: 'dustline--dev',
          environment: 'dev',
          appId: 'x',
        ).toString(),
        'JustCloudOptions(game: dustline--dev, environment: dev, appId: x)',
      );
      expect(production.toString(), 'JustCloudOptions(game: dustline)');
    });

    test('fromConfig: the environment\'s game, and its name', () {
      final options = JustCloudOptions.fromConfig(
        dev(),
        appId: 'skyline-sprint--dev:android:d3v8k2m9q1',
      );
      expect(
        options,
        const JustCloudOptions(
          game: 'skyline-sprint--dev',
          environment: 'dev',
          playersApi: 'https://players.example.on.aws/',
          dataApi: 'https://data.example.on.aws/',
          playersGoogleClientId: '1234-abc.apps.googleusercontent.com',
          appId: 'skyline-sprint--dev:android:d3v8k2m9q1',
          apiKey: 'jcs_Dev0Dev1Dev2Dev3Dev4Dev5Dev6Dev7',
        ),
      );
      // Without "environment" (a config from before environments), and
      // with it: production.
      expect(
        JustCloudOptions.fromConfig(_config(), appId: _ios).environment,
        'production',
      );
      expect(
        JustCloudOptions.fromConfig(
          _config()
            ..['project'] = 'skyline-sprint'
            ..['environment'] = 'production',
          appId: _ios,
        ),
        JustCloudOptions.fromConfig(_config(), appId: _ios),
      );
    });

    test('ConfigFile: project and environment, read or implied', () {
      final production = ConfigFile.fromJson(_config());
      expect(production.project, 'skyline-sprint');
      expect(production.environment, 'production');
      expect(production.isProduction, isTrue);
      final file = ConfigFile.fromJson(dev());
      expect(file.game, 'skyline-sprint--dev');
      expect(file.project, 'skyline-sprint');
      expect(file.environment, 'dev');
      expect(file.isProduction, isFalse);
      expect(ConfigFile.fileNameFor('production'), 'just_cloud_services.json');
      expect(ConfigFile.fileNameFor('dev'), 'just_cloud_services.dev.json');
      // The longest game ID there can be: 40 characters, with "--".
      final long = ConfigFile.fromJson({
        ...dev(),
        'project': 'a' * 26,
        'environment': 'abcdefghijkl',
        'game': '${'a' * 26}--abcdefghijkl',
        'apps': [
          {
            'appId': '${'a' * 26}--abcdefghijkl:web:a1b2c3d4e5',
            'platform': 'web',
            'apiKey': _key,
          },
        ],
      });
      expect(long.game.length, 40);
      expect(isEnvironmentName('production'), isTrue);
      expect(isEnvironmentName('qa'), isTrue);
      for (final name in ['q', 'Dev', '2dev', 'dev-1', 'abcdefghijklm', '']) {
        expect(isEnvironmentName(name), isFalse, reason: name);
      }
    });

    test('ConfigFile: an environment or project that can\'t be', () {
      expect(
        () => ConfigFile.fromJson(dev()..['environment'] = 'Dev 1'),
        _formatError(
          'The config has a problem: The config\'s "environment" is "Dev 1": '
          'production, or 2 to 12 lowercase letters and digits, starting '
          'with a letter.',
        ),
      );
      expect(
        () => ConfigFile.fromJson(dev()..['environment'] = 7),
        _formatError(
          'The config has a problem: The config\'s "environment" is 7, not '
          'text.',
        ),
      );
      expect(
        () => ConfigFile.fromJson(dev()..['project'] = 'Skyline Sprint'),
        _formatError(
          'The config has a problem: The config\'s "project" is "Skyline '
          'Sprint": a project ID is 3 to 40 lowercase letters, digits and '
          '"-", starting with a letter or digit.',
        ),
      );
      expect(
        () => ConfigFile.fromJson(dev()..remove('project')),
        _formatError(
          'The config has a problem: The config is for the environment '
          '"dev", and has no "project": download it again.',
        ),
      );
    });

    test('ConfigFile: a game that isn\'t its environment\'s', () {
      // Production's game is its project.
      expect(
        () => ConfigFile.fromJson(_config()..['project'] = 'dustline'),
        _formatError(
          'The config has a problem: The config\'s "game" is '
          '"skyline-sprint", not "dustline": production\'s game is its '
          'project\'s ID.',
        ),
      );
      // Another's is {project}--{environment}.
      expect(
        () => ConfigFile.fromJson(dev()..['environment'] = 'uat'),
        _formatError(
          'The config has a problem: The config\'s "game" is '
          '"skyline-sprint--dev", not "skyline-sprint--uat": an '
          'environment\'s game is its project\'s ID, "--" and its name.',
        ),
      );
      // A dev config without "environment" is production's: it isn't.
      expect(
        () => ConfigFile.fromJson(dev()..remove('environment')),
        _formatError(
          'The config has a problem: The config\'s "game" is '
          '"skyline-sprint--dev", not "skyline-sprint": production\'s game '
          'is its project\'s ID.',
        ),
      );
      // Too long for the 40 characters of a game ID: the game says so.
      final long = '${'a' * 30}--abcdefghijkl';
      expect(
        () => ConfigFile.fromJson({
          ...dev(),
          'project': 'a' * 30,
          'environment': 'abcdefghijkl',
          'game': long,
          'apps': <Object>[],
        }),
        _formatError(
          'The config has a problem: The config\'s "game" is "$long": a '
          'project ID is 3 to 40 lowercase letters, digits and "-", starting '
          'with a letter or digit.',
        ),
      );
    });
  });

  group('JustCloud.initialize', () {
    const options = JustCloudOptions(
      game: 'dustline',
      playersApi: 'https://players.example/',
      dataApi: 'https://data.example/',
      playersGoogleClientId: 'google-client',
      appId: 'dustline:windows:abcdefghij',
      apiKey: _key,
    );

    test('sets the default for every class', () async {
      expect(JustCloud.options, isNull);
      JustCloud.initialize(options);
      expect(JustCloud.options, options);

      final players = FakePlayers();
      final auth = JustCloudAuthProvider(
        sessions: MemorySessionStore(),
        client: players.client,
      );
      expect(auth.game, 'dustline');
      expect(auth.apiUrl, 'https://players.example/');
      expect(auth.googleClientId, 'google-client');
      expect(auth.apiKey, _key);
      await auth.signIn();
      expect(players.calls, ['POST anonymous']);

      expect(DataApi(auth).apiUrl, 'https://data.example/');
      expect(JustCloudFiles().game, 'dustline');
    });

    test('what a class is given comes first', () {
      JustCloud.initialize(options);
      final auth = JustCloudAuthProvider(
        game: 'dustline',
        apiUrl: 'https://mine.example/',
        googleClientId: 'mine',
        apiKey: 'jcs_mineminemineminemineminemine12',
        sessions: MemorySessionStore(),
      );
      expect(auth.apiUrl, 'https://mine.example/');
      expect(auth.googleClientId, 'mine');
      expect(auth.apiKey, 'jcs_mineminemineminemineminemine12');
      expect(
        DataApi(auth, apiUrl: 'https://d.example/').apiUrl,
        'https://d.example/',
      );
      expect(JustCloudFiles(game: 'other').game, 'other');

      // An empty key: none at all.
      expect(
        JustCloudAuthProvider(
          apiKey: '',
          sessions: MemorySessionStore(),
        ).apiKey,
        isNull,
      );
    });

    test('the options\' key goes only to the options\' game', () {
      JustCloud.initialize(options);
      final other = JustCloudAuthProvider(
        game: 'other-game',
        sessions: MemorySessionStore(),
      );
      expect(other.apiKey, isNull, reason: 'JUST_CLOUD_API_KEY is unset here');
      expect(other.apiUrl, 'https://players.example/');
    });

    test('again: classes made afterwards take the new options', () {
      JustCloud.initialize(options);
      final first = JustCloudAuthProvider(sessions: MemorySessionStore());
      JustCloud.initialize(const JustCloudOptions(game: 'second'));
      expect(first.game, 'dustline');
      final second = JustCloudAuthProvider(sessions: MemorySessionStore());
      expect(second.game, 'second');
      // Left out of the options: the --dart-defines, unset in tests.
      expect(second.apiUrl, playersApiUrl);
      expect(second.apiKey, isNull);
    });

    test('without a game anywhere, a StateError says what to do', () {
      final wanted = throwsA(
        isA<StateError>().having(
          (e) => e.message,
          'message',
          allOf(
            contains('has no game'),
            contains(
              'JustCloud.initialize(DefaultJustCloudOptions.currentPlatform)',
            ),
          ),
        ),
      );
      expect(() => JustCloudAuthProvider(), wanted);
      expect(() => JustCloudFiles(), wanted);
    });

    test('calls go to the options\' addresses', () async {
      final urls = <Uri>[];
      JustCloud.initialize(options);
      final players = FakePlayers();
      final auth = JustCloudAuthProvider(
        sessions: MemorySessionStore(),
        client: MockClient((req) async {
          urls.add(req.url);
          // A request a MockClient has can't be sent again: a copy.
          return http.Response.fromStream(
            await players.client.send(
              http.Request(req.method, req.url)
                ..headers.addAll(req.headers)
                ..bodyBytes = req.bodyBytes,
            ),
          );
        }),
      );
      await auth.signIn();
      expect(
        urls.single.toString(),
        'https://players.example/v1/dustline/anonymous',
      );
    });
  });
}
