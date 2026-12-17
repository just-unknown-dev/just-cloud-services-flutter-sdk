import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:just_cloud_services_flutter_sdk/just_cloud_services_flutter_sdk.dart';
import 'package:just_cloud_services_flutter_sdk/src/app_identity.dart';
import 'package:package_info_plus/package_info_plus.dart';

import 'fake_data.dart';
import 'fake_players.dart';
import 'fake_storage.dart';

const _key = 'jcs_4Kq9xT2mVb7Lw3Np8Rz5Hc6Jd1Fg0YsA';
const _package = 'com.example.dustline';

/// The signing certificate's SHA-256 as `package_info_plus` gives it on
/// Android: uppercase hex, no colons.
const _signature =
    'A1B2C3D4E5F60718293A4B5C6D7E8F90A1B2C3D4E5F60718293A4B5C6D7E8F90';

/// As the key check keeps it: lowercase.
const _fingerprint =
    'a1b2c3d4e5f60718293a4b5c6d7e8f90a1b2c3d4e5f60718293a4b5c6d7e8f90';

const _android = {
  'x-just-android-package': _package,
  'x-just-android-cert': _fingerprint,
};

const _missing =
    'dustline needs an API key: build the game with its config from the '
    'dashboard.';
const _unknown =
    "That API key isn't one of dustline's: download the project's config "
    'again.';
const _otherApp =
    "That API key belongs to another app of dustline: check the app's "
    'package, certificate, bundle or web address in the dashboard.';

/// The `x-just-…` headers among [headers].
Map<String, String> _keyHeaders(Map<String, String> headers) => {
  for (final MapEntry(:key, :value) in headers.entries)
    if (key.toLowerCase().startsWith('x-just-')) key.toLowerCase(): value,
};

Matcher _keyRefused<T extends PlayersException>(String message) => throwsA(
  isA<T>()
      .having((e) => e.status, 'status', 403)
      .having((e) => e.code, 'code', 'api-key-invalid')
      .having((e) => e.message, 'message', message),
);

void main() {
  late FakePlayers players;
  late FakeData server;
  late int reads;

  /// The game runs on [platform], as an app with [package] signed with
  /// [signature] (for Android, iOS and macOS).
  void runAs(
    JustCloudPlatform platform, {
    String package = _package,
    String signature = _signature,
  }) {
    debugResetAppIdentity();
    debugPlatform = platform;
    readPackageInfo = () async {
      reads++;
      return PackageInfo(
        appName: 'Dustline',
        packageName: package,
        version: '1.1.0',
        buildNumber: '3',
        buildSignature: platform == JustCloudPlatform.android ? signature : '',
      );
    };
  }

  JustCloudAuthProvider provider({
    String? apiKey = _key,
    SessionStore? sessions,
  }) => JustCloudAuthProvider(
    game: 'dustline',
    apiUrl: 'https://players.example/',
    apiKey: apiKey,
    sessions: sessions ?? MemorySessionStore(),
    client: players.client,
  );

  DataApi api(JustCloudAuthProvider auth) => DataApi(
    auth,
    apiUrl: 'https://data.example',
    client: server.client,
    wait: (_) async {},
  );

  setUp(() {
    players = FakePlayers();
    server = FakeData(players);
    reads = 0;
    runAs(JustCloudPlatform.android);
  });

  tearDown(() {
    debugResetAppIdentity();
    JustCloud.reset();
  });

  group('headers', () {
    const sent = {
      JustCloudPlatform.android: {'x-just-key': _key, ..._android},
      JustCloudPlatform.ios: {'x-just-key': _key, 'x-just-bundle': _package},
      JustCloudPlatform.macos: {'x-just-key': _key, 'x-just-bundle': _package},
      JustCloudPlatform.web: {'x-just-key': _key},
      JustCloudPlatform.windows: {'x-just-key': _key},
      JustCloudPlatform.linux: {'x-just-key': _key},
    };
    for (final MapEntry(key: platform, value: headers) in sent.entries) {
      test('${platform.name}: every players and data call sends '
          '${headers.keys.join(', ')}', () async {
        runAs(platform);
        // Required, with this app's headers: the calls go through.
        final app = {...headers}..remove('x-just-key');
        players
          ..requireKeys = true
          ..keys[_key] = app;
        final auth = provider();
        await auth.signIn();
        await auth.refreshPlayer();
        final data = JustCloudData.using(api(auth));
        await data.set('progress', {'level': 1});
        expect((await data.get('progress'))!.value, {'level': 1});
        await auth.signOut();

        expect(players.calls, ['POST anonymous', 'GET me', 'POST sign-out']);
        expect(server.calls, hasLength(2));
        expect(players.headers.map(_keyHeaders), everyElement(headers));
        expect(server.headers.map(_keyHeaders), everyElement(headers));
        expect(reads, switch (platform) {
          JustCloudPlatform.android ||
          JustCloudPlatform.ios ||
          JustCloudPlatform.macos => 1,
          _ => 0,
        }, reason: 'the app is read once, and kept');
      });
    }

    test('no key: no headers, and nothing read', () async {
      final auth = provider(apiKey: null);
      expect(auth.apiKey, isNull, reason: 'JUST_CLOUD_API_KEY is unset here');
      await auth.signIn();
      await JustCloudData.using(api(auth)).set('progress', 1);
      expect(players.headers.map(_keyHeaders), everyElement(isEmpty));
      expect(server.headers.map(_keyHeaders), everyElement(isEmpty));
      expect(reads, 0);
    });

    test('the key from JustCloud.initialize', () async {
      runAs(JustCloudPlatform.ios);
      JustCloud.initialize(
        const JustCloudOptions(
          game: 'dustline',
          playersApi: 'https://players.example/',
          apiKey: _key,
        ),
      );
      final auth = JustCloudAuthProvider(
        sessions: MemorySessionStore(),
        client: players.client,
      );
      await auth.signIn();
      expect(_keyHeaders(players.headers.single), {
        'x-just-key': _key,
        'x-just-bundle': _package,
      });
    });

    test('the certificate goes as lowercase hex, without colons', () {
      expect(fingerprintOf(_signature), _fingerprint);
      final colons = [
        for (var i = 0; i < _signature.length; i += 2)
          _signature.substring(i, i + 2),
      ].join(':');
      expect(fingerprintOf(colons), _fingerprint);
      expect(fingerprintOf('$_signature\n'), _fingerprint);
      // A SHA-1's length is never a fingerprint the key check keeps.
      expect(fingerprintOf(_signature.substring(0, 40)), isNull);
      expect(fingerprintOf(''), isNull);
      expect(fingerprintOf('not a fingerprint'), isNull);
      expect(fingerprintOf(_signature.substring(2)), isNull);
    });

    test('an Android app with no signature read sends its package', () async {
      runAs(JustCloudPlatform.android, signature: '');
      await provider().signIn();
      expect(_keyHeaders(players.headers.single), {
        'x-just-key': _key,
        'x-just-android-package': _package,
      });
    });

    test('when the app can\'t be read, the key goes alone', () async {
      final printed = <String?>[];
      final original = debugPrint;
      debugPrint = (message, {wrapWidth}) => printed.add(message);
      addTearDown(() => debugPrint = original);
      runAs(JustCloudPlatform.ios);
      readPackageInfo = () async {
        reads++;
        throw PlatformException(code: 'channel-error');
      };
      final auth = provider();
      await auth.signIn();
      await auth.refreshPlayer();
      expect(
        players.headers.map(_keyHeaders),
        everyElement({'x-just-key': _key}),
      );
      expect(reads, 1);
      expect(printed.single, contains('couldn’t read this app’s bundle ID'));
    });

    test('the running platform', () {
      addTearDown(() => debugDefaultTargetPlatformOverride = null);
      debugPlatform = null;
      for (final (target, platform) in [
        (TargetPlatform.android, JustCloudPlatform.android),
        (TargetPlatform.iOS, JustCloudPlatform.ios),
        (TargetPlatform.macOS, JustCloudPlatform.macos),
        (TargetPlatform.windows, JustCloudPlatform.windows),
        (TargetPlatform.linux, JustCloudPlatform.linux),
        (TargetPlatform.fuchsia, null),
      ]) {
        debugDefaultTargetPlatformOverride = target;
        expect(runningPlatform(), platform, reason: '$target');
      }
    });
  });

  group('never on addresses that aren\'t the APIs\'', () {
    test('signed uploads and downloads', () async {
      players.keys[_key] = _android;
      players.requireKeys = true;
      final auth = provider();
      await auth.signIn();
      final files = JustCloudPlayerFiles.using(api(auth));
      await files.upload('saves/slot1.bin', [1, 2, 3]);
      expect(await files.download('saves/slot1.bin'), [1, 2, 3]);

      expect(server.storage.calls, hasLength(2));
      for (final headers in server.storage.headers) {
        expect(_keyHeaders(headers), isEmpty);
        expect(
          headers.keys.map((k) => k.toLowerCase()),
          isNot(contains('authorization')),
        );
      }
      // While every data API call carries the key.
      expect(server.calls, hasLength(3));
      expect(
        server.headers.map(_keyHeaders),
        everyElement({'x-just-key': _key, ..._android}),
      );
    });

    test('Play\'s game files', () async {
      JustCloud.initialize(
        const JustCloudOptions(game: 'dustline', apiKey: _key),
      );
      final cdn = FakeCdn()..put('levels/1.json', [1]);
      final files = JustCloudFiles(client: cdn.client);
      await files.list();
      await files.download('levels/1.json');
      expect(cdn.calls, ['GET /files.json', 'GET /files/levels/1.json']);
      expect(cdn.headers.map(_keyHeaders), everyElement(isEmpty));
      expect(reads, 0);
    });
  });

  group('api-key-invalid', () {
    setUp(() {
      players
        ..requireKeys = true
        ..keys[_key] = _android;
    });

    test(
      'from the players API: the server\'s words, never tried again',
      () async {
        await expectLater(
          provider(apiKey: null).signIn(),
          _keyRefused<PlayersException>(_missing),
        );
        await expectLater(
          provider(apiKey: 'jcs_${'x' * 32}').signIn(),
          _keyRefused<PlayersException>(_unknown),
        );
        runAs(JustCloudPlatform.android, package: 'com.copy.dustline');
        await expectLater(
          provider().signIn(),
          _keyRefused<PlayersException>(_otherApp),
        );
        runAs(
          JustCloudPlatform.android,
          signature: 'B$_signature'.substring(0, 64),
        );
        await expectLater(
          provider().signIn(),
          _keyRefused<PlayersException>(_otherApp),
        );
        expect(players.calls, List.filled(4, 'POST anonymous'));
        expect(players.players, isEmpty);
      },
    );

    test('a kept session isn\'t taken as over', () async {
      final sessions = MemorySessionStore();
      players.keys[_key] = _android;
      await provider(sessions: sessions).signIn();
      final kept = sessions.values['just_cloud.dustline.session'];

      // The project's key is deleted: this build's is no longer one.
      players.keys.clear();
      final again = provider(sessions: sessions);
      await expectLater(
        again.signIn(),
        _keyRefused<PlayersException>(_unknown),
      );
      expect(sessions.values['just_cloud.dustline.session'], kept);
      expect(again.isSignedIn, isFalse);
      expect(players.calls, ['POST anonymous', 'POST session']);
      expect(players.players, hasLength(1), reason: 'no new anonymous player');
    });

    test(
      'from the data API: a DataException, not renewed or retried',
      () async {
        final auth = provider();
        await auth.signIn();
        players.keys.clear();
        await expectLater(
          JustCloudData.using(api(auth)).get('progress'),
          _keyRefused<DataException>(_unknown),
        );
        expect(server.calls, hasLength(1));
        expect(players.calls, ['POST anonymous'], reason: 'no session refresh');
        expect(auth.isSignedIn, isTrue);
      },
    );

    test('signing out and deleting the account need no key', () async {
      final one = provider();
      final two = provider();
      await one.signIn();
      await two.signIn();
      players.keys.clear();
      await one.signOut();
      await two.deleteAccount();
      expect(players.calls.skip(2), ['POST sign-out', 'DELETE me']);
      expect(players.sessions, isEmpty);
      expect(players.players, hasLength(1));
    });

    test('analytics stops sending for the run, and keeps queueing', () async {
      runAs(JustCloudPlatform.windows);
      players.keys[_key] = const {};
      final auth = provider();
      await auth.signIn();
      players.keys.clear();
      final store = MemorySessionStore();
      JustCloudAnalytics analytics() => JustCloudAnalytics.using(
        api(auth),
        store: store,
        lifecycle: const Stream.empty(),
        now: () => DateTime.utc(2026, 12, 17, 10),
      );
      final a = analytics();
      await a.start();
      a.logEvent('one');
      await a.flush();
      expect(a.stopped, isTrue);
      expect(a.error.value?.code, 'api-key-invalid');
      a.logEvent('two');
      await a.flush();
      await a.stop();
      expect(server.calls.where((c) => c == 'POST events'), hasLength(1));
      expect(a.queued, 4, reason: 'session_start, one, two, session_end');

      // A later start the key check lets through sends them.
      players.keys[_key] = const {};
      final b = analytics();
      await b.start();
      await b.flush();
      await b.stop();
      expect(
        [
          for (final request in server.eventRequests)
            for (final event in request) event['name'],
        ],
        [
          'session_start',
          'one',
          'two',
          'session_end',
          'session_start',
          'session_end',
        ],
      );
    });
  });
}
