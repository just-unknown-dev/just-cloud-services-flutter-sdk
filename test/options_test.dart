import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:just_cloud_services_flutter_sdk/just_cloud_services_flutter_sdk.dart';
import 'package:just_cloud_services_flutter_sdk/src/app_identity.dart';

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
          'https:// address.\n'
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
