import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:just_cloud_services_flutter_sdk/just_cloud_services_flutter_sdk.dart';
import 'package:just_cloud_services_flutter_sdk/src/app_identity.dart';
import 'package:package_info_plus/package_info_plus.dart';

import 'fake_remote_config.dart';

const _key = 'jcs_4Kq9xT2mVb7Lw3Np8Rz5Hc6Jd1Fg0YsA';

/// Where the last fetch is kept, for the game `dustline`.
const _kept = 'just_cloud.dustline.remote_config';

/// The `x-just-…` headers among [headers].
Map<String, String> _keyHeaders(Map<String, String> headers) => {
  for (final MapEntry(:key, :value) in headers.entries)
    if (key.toLowerCase().startsWith('x-just-')) key.toLowerCase(): value,
};

/// Whether [headers] have an `Authorization` header.
bool _authorized(Map<String, String> headers) =>
    headers.keys.any((key) => key.toLowerCase() == 'authorization');

/// A [DataException] with [status] and [code].
Matcher _refused(int? status, [String? code]) => throwsA(
  isA<DataException>()
      .having((e) => e.status, 'status', status)
      .having((e) => e.code, 'code', code),
);

/// A client that says whether it was closed.
class _Client extends http.BaseClient {
  _Client(this._inner);

  final http.Client _inner;
  var closed = false;

  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) =>
      _inner.send(request);

  @override
  void close() => closed = true;
}

/// A store that can't read or write.
class _BrokenStore implements SessionStore {
  @override
  Future<String?> read(String key) async => throw StateError('broken');

  @override
  Future<void> write(String key, String value) async =>
      throw StateError('broken');

  @override
  Future<void> delete(String key) async => throw StateError('broken');
}

void main() {
  late FakeRemoteConfig server;
  late MemorySessionStore store;
  late DateTime clock;
  late List<Duration> waits;

  JustCloudRemoteConfig config({
    Map<String, Object?> defaults = const {},
    String? apiKey = _key,
    String apiUrl = 'https://data.example',
    http.Client? client,
    SessionStore? sessions,
    Duration minimumFetchInterval = const Duration(hours: 1),
  }) => JustCloudRemoteConfig(
    defaults: defaults,
    game: 'dustline',
    apiUrl: apiUrl,
    apiKey: apiKey,
    client: client ?? server.client,
    store: sessions ?? store,
    minimumFetchInterval: minimumFetchInterval,
    now: () => clock,
    wait: (pause) async => waits.add(pause),
  );

  setUp(() {
    server = FakeRemoteConfig();
    store = MemorySessionStore();
    clock = DateTime.utc(2026, 12, 20, 12);
    waits = [];
    debugResetAppIdentity();
    debugPlatform = JustCloudPlatform.windows;
  });

  tearDown(() {
    debugResetAppIdentity();
    JustCloud.reset();
  });

  group('values', () {
    test('before a fetch, the getters answer the defaults, and nothing is '
        'called', () async {
      final c = config(
        defaults: {
          'speed': 1.5,
          'lives': 3,
          'whole': 3.0,
          'event': true,
          'welcome': 'Hi',
          'table': {'a': 1},
        },
      );
      expect(c.getDouble('speed'), 1.5);
      expect(c.getInt('lives'), 3);
      expect(c.getDouble('lives'), 3.0);
      expect(c.getInt('whole'), 3, reason: '3.0 is whole');
      expect(c.getBool('event'), isTrue);
      expect(c.getString('welcome'), 'Hi');
      expect(c.getJson('table'), {'a': 1});
      expect(c.all, {
        'speed': 1.5,
        'lives': 3,
        'whole': 3.0,
        'event': true,
        'welcome': 'Hi',
        'table': {'a': 1},
      });
      expect(() => c.all['speed'] = 2, throwsUnsupportedError);
      expect(c.has('speed'), isFalse, reason: 'not fetched');
      expect((c.version, c.updated, c.lastFetched), (0, null, null));
      expect(
        (
          c.getBool('none'),
          c.getInt('none'),
          c.getDouble('none'),
          c.getString('none'),
          c.getJson('none'),
        ),
        (false, 0, 0.0, '', null),
      );
      expect(server.calls, isEmpty);
      await c.close();
    });

    test('the getters take a fetched value of their type, then the '
        "default's, and never read strings as numbers or bools", () async {
      server.set({
        'flag': true,
        'yes': 'true',
        'lives': 5.0,
        'speed': 2,
        'count': '7',
        'half': 2.5,
        'ratio': 0.25,
        'name': 'Dustline',
        'nothing': null,
        'table': {
          'a': [1, 2],
          'b': null,
        },
      });
      final c = config(
        defaults: {
          'flag': false,
          'yes': false,
          'count': 4,
          'half': 1,
          'ratio': 'x',
          'name': 'Default',
          'nothing': 'default',
          'missing': 9,
        },
      );
      await c.fetch();

      expect(c.getBool('flag'), isTrue);
      expect(c.getBool('yes'), isFalse, reason: "'true' isn't a bool");
      expect(c.getBool('missing'), isFalse, reason: '9 isn’t a bool either');

      expect(c.getInt('lives'), 5, reason: '5.0 is whole');
      expect(c.getInt('speed'), 2);
      expect(c.getInt('count'), 4, reason: "'7' isn't a number");
      expect(c.getInt('half'), 1, reason: '2.5 isn’t whole');
      expect(c.getInt('ratio'), 0, reason: 'neither is whole');
      expect(c.getInt('missing'), 9);

      expect(c.getDouble('speed'), 2.0);
      expect(c.getDouble('half'), 2.5);
      expect(c.getDouble('ratio'), 0.25);
      expect(c.getDouble('name'), 0.0);

      expect(c.getString('name'), 'Dustline');
      expect(c.getString('speed'), '', reason: 'numbers aren’t strings');
      expect(c.getString('nothing'), 'default', reason: 'null isn’t one');

      expect(c.getJson('nothing'), isNull, reason: 'the dashboard set null');
      expect(c.getJson('table'), {
        'a': [1, 2],
        'b': null,
      });
      expect(c.getJson('missing'), 9);

      expect(c.has('table'), isTrue);
      expect(c.has('nothing'), isTrue);
      expect(c.has('missing'), isFalse);
      expect(c.all, {
        'flag': true,
        'yes': 'true',
        'lives': 5.0,
        'speed': 2,
        'count': '7',
        'half': 2.5,
        'ratio': 0.25,
        'name': 'Dustline',
        'nothing': null,
        'table': {
          'a': [1, 2],
          'b': null,
        },
        'missing': 9,
      });

      final table = c.getJson('table')! as Map<String, Object?>;
      expect(() => table['c'] = 1, throwsUnsupportedError);
      expect(() => (table['a']! as List)[0] = 3, throwsUnsupportedError);
      await c.close();
    });

    test('a fetch keeps the version and when it was set', () async {
      final c = config();
      expect(await c.fetch(), isFalse, reason: 'nothing set yet');
      expect((c.version, c.updated), (0, null));
      expect(c.lastFetched, clock);
      expect(c.all, isEmpty);

      server.set({'speed': 2}, updated: '2026-12-20T11:30:00Z');
      clock = clock.add(const Duration(hours: 2));
      expect(await c.fetch(), isTrue);
      expect(c.version, 1);
      expect(c.updated, DateTime.utc(2026, 12, 20, 11, 30));
      expect(c.lastFetched, DateTime.utc(2026, 12, 20, 14));
      await c.close();
    });
  });

  group('calls', () {
    test('send the API key with the app’s headers, and never an '
        'Authorization header', () async {
      debugResetAppIdentity();
      debugPlatform = JustCloudPlatform.android;
      readPackageInfo = () async => PackageInfo(
        appName: 'Dustline',
        packageName: 'com.example.dustline',
        version: '1.3.0',
        buildNumber: '1',
        buildSignature:
            'A1B2C3D4E5F60718293A4B5C6D7E8F90A1B2C3D4E5F60718293A4B5C6D7E8F90',
      );
      final c = config();
      await c.fetch();
      expect(server.calls, ['GET /v1/dustline/config']);
      expect(_keyHeaders(server.headers.single), {
        'x-just-key': _key,
        'x-just-android-package': 'com.example.dustline',
        'x-just-android-cert':
            'a1b2c3d4e5f60718293a4b5c6d7e8f90a1b2c3d4e5f60718293a4b5c6d7e8f90',
      });
      expect(_authorized(server.headers.single), isFalse);
      await c.close();
    });

    test('without an API key, send none', () async {
      final c = config(apiKey: '');
      expect(c.apiKey, isNull);
      await c.fetch();
      expect(_keyHeaders(server.headers.single), isEmpty);
      expect(_authorized(server.headers.single), isFalse);
      await c.close();
    });

    test('a project that requires keys refuses a build without one', () async {
      server.keys = {_key};
      final without = config(apiKey: '');
      await expectLater(without.fetch(), _refused(403, 'api-key-invalid'));
      final key = config();
      await key.fetch();
      expect(key.lastFetched, clock);
      await without.close();
      await key.close();
    });

    test('take the game, address and key from JustCloud.initialize', () async {
      JustCloud.initialize(
        const JustCloudOptions(
          game: 'dustline',
          dataApi: 'https://data.example/stage',
          apiKey: _key,
        ),
      );
      final c = JustCloudRemoteConfig(client: server.client, store: store);
      expect(
        (c.game, c.apiUrl, c.apiKey),
        ('dustline', 'https://data.example/stage', _key),
      );
      await c.fetch();
      expect(server.calls, ['GET /stage/v1/dustline/config']);
      expect(_keyHeaders(server.headers.single), {'x-just-key': _key});
      expect(_authorized(server.headers.single), isFalse);
      await c.close();

      final none = JustCloudRemoteConfig(apiKey: '', client: server.client);
      expect(none.apiKey, isNull, reason: 'an empty key sends none');
      await none.close();
    });

    test('need a game, and an address', () async {
      expect(
        () => JustCloudRemoteConfig(store: store),
        throwsA(
          isA<StateError>().having(
            (e) => e.message,
            'message',
            contains('JustCloudRemoteConfig has no game'),
          ),
        ),
      );
      final c = config(apiUrl: '');
      await expectLater(c.fetch(), throwsStateError);
      await expectLater(c.start(), throwsStateError);
      expect(server.calls, isEmpty);
      await c.close();
    });
  });

  group('fetch', () {
    test('waits minimumFetchInterval after a fetch that worked, unless '
        'forced', () async {
      server.set({'speed': 2});
      final c = config();
      expect(await c.fetch(), isTrue);
      expect(server.calls, hasLength(1));

      clock = clock.add(const Duration(minutes: 59));
      server.set({'speed': 3});
      expect(await c.fetch(), isFalse, reason: 'too soon');
      expect(server.calls, hasLength(1));
      expect(c.getInt('speed'), 2);

      expect(await c.fetch(force: true), isTrue);
      expect(server.calls, hasLength(2));
      expect(c.getInt('speed'), 3);
      expect(c.lastFetched, clock);

      clock = clock.add(const Duration(hours: 1));
      expect(await c.fetch(), isFalse, reason: 'fetched, nothing changed');
      expect(server.calls, hasLength(3));

      // A refused fetch doesn't count.
      clock = clock.add(const Duration(hours: 1));
      server.refuseNext.add((429, 'too-many-requests'));
      await expectLater(c.fetch(), _refused(429, 'too-many-requests'));
      expect(server.calls, hasLength(4), reason: 'a 429 isn’t tried again');
      await c.fetch();
      expect(server.calls, hasLength(5));

      // A clock set back fetches.
      clock = clock.subtract(const Duration(days: 1));
      await c.fetch();
      expect(server.calls, hasLength(6));
      await c.close();
    });

    test('with no minimum interval, fetches every time', () async {
      final c = config(minimumFetchInterval: Duration.zero);
      await c.fetch();
      await c.fetch();
      expect(server.calls, hasLength(2));
      await c.close();
    });

    test('calls made while one is on the way share it', () async {
      server.set({'speed': 2});
      final c = config();
      final first = c.fetch();
      final second = c.fetch(force: true);
      expect(await first, isTrue);
      expect(await second, isTrue);
      expect(server.calls, hasLength(1));
      await c.close();
    });

    test('403 service-off: throws, keeping the values', () async {
      server.set({'speed': 2});
      final c = config();
      await c.fetch();
      server.refuseNext.add((403, 'service-off'));
      await expectLater(
        c.fetch(force: true),
        throwsA(
          isA<DataException>()
              .having((e) => e.status, 'status', 403)
              .having((e) => e.code, 'code', 'service-off')
              .having((e) => e.errors, 'errors', [FakeRemoteConfig.refusal]),
        ),
      );
      expect(c.getInt('speed'), 2);
      expect(c.version, 1);
      await c.close();
    });

    test('a busy service (503) is tried again, up to 3 times', () async {
      server.set({'speed': 2});
      server.refuseNext.addAll([(503, null), (503, null)]);
      final c = config();
      expect(await c.fetch(), isTrue);
      expect(server.calls, hasLength(3));
      expect(waits, [const Duration(seconds: 1), const Duration(seconds: 2)]);

      server.refuseNext.addAll([(503, null), (503, null), (503, null)]);
      await expectLater(c.fetch(force: true), _refused(503));
      expect(server.calls, hasLength(6));
      expect(c.getInt('speed'), 2);
      await c.close();
    });

    test('unreachable: a null status, keeping the values', () async {
      server.set({'speed': 2});
      final c = config();
      await c.fetch();
      server.unreachable = true;
      await expectLater(
        c.fetch(force: true),
        throwsA(
          isA<DataException>()
              .having((e) => e.status, 'status', null)
              .having((e) => e.message, 'message', contains('Couldn’t reach')),
        ),
      );
      expect(c.getInt('speed'), 2);
      await c.close();
    });

    test('an answer it can’t read throws, keeping the values', () async {
      server.set({'speed': 2});
      final c = config();
      await c.fetch();
      final kept = store.values[_kept];
      final fetched = c.lastFetched;
      clock = clock.add(const Duration(hours: 2));
      for (final body in [
        '[1, 2]',
        '{"values": [1], "version": 2}',
        '{"version": 2}',
        'not json',
      ]) {
        server.answerWith = body;
        await expectLater(c.fetch(), _refused(200), reason: body);
        expect(c.getInt('speed'), 2, reason: body);
        expect((c.version, c.lastFetched), (1, fetched), reason: body);
      }
      expect(store.values[_kept], kept);
      await c.close();
    });
  });

  group('the device', () {
    test('start loads the kept values first, and fetches only when they’re '
        'old', () async {
      server.set({'speed': 2, 'mode': 'fast'});
      final first = config(defaults: {'speed': 1});
      await first.start();
      expect(server.calls, hasLength(1));
      expect(first.getInt('speed'), 2);
      expect(jsonDecode(store.values[_kept]!), {
        'game': 'dustline',
        'values': {'speed': 2, 'mode': 'fast'},
        'version': 1,
        'updated': '2026-12-20T10:00:00.000Z',
        'fetched': '2026-12-20T12:00:00.000Z',
      });
      await first.close();

      // The next start, 10 minutes later: the kept values, and no call.
      clock = clock.add(const Duration(minutes: 10));
      server.set({'speed': 3});
      final second = config(defaults: {'speed': 1});
      final changes = <Set<String>>[];
      second.changes.listen(changes.add);
      await second.start();
      expect(server.calls, hasLength(1));
      expect(second.getInt('speed'), 2);
      expect(second.getString('mode'), 'fast');
      expect(second.version, 1);
      expect(second.updated, DateTime.utc(2026, 12, 20, 10));
      expect(second.lastFetched, DateTime.utc(2026, 12, 20, 12));
      await pumpEventQueue();
      expect(changes, isEmpty, reason: 'only fetches say what changed');

      // An hour on, start again: the values are old, so it fetches.
      clock = clock.add(const Duration(hours: 1));
      await second.start();
      expect(server.calls, hasLength(2));
      expect(second.getInt('speed'), 3);
      await pumpEventQueue();
      expect(changes, [
        {'speed', 'mode'},
      ]);
      await second.close();
    });

    test('offline, start goes on with the kept values', () async {
      server.set({'speed': 2});
      final first = config();
      await first.start();
      await first.close();

      clock = clock.add(const Duration(days: 1));
      server.unreachable = true;
      final c = config(defaults: {'speed': 1});
      await c.start();
      expect(server.calls, hasLength(2), reason: 'tried');
      expect(c.getInt('speed'), 2);
      expect(c.version, 1);
      expect(c.lastFetched, DateTime.utc(2026, 12, 20, 12));
      await c.close();
    });

    test('start never throws for the network or the server', () async {
      server.unreachable = true;
      final c = config(defaults: {'speed': 1});
      await c.start();
      expect(c.getInt('speed'), 1);
      expect(c.lastFetched, isNull);
      expect(store.values, isEmpty);

      server.unreachable = false;
      server.refuseNext.add((403, 'service-off'));
      await c.start();
      expect(c.getInt('speed'), 1);

      server.set({'speed': 4});
      await c.start();
      expect(c.getInt('speed'), 4);
      expect(server.calls, hasLength(3));
      await c.close();
    });

    test('kept values for another game, or that can’t be read, are passed '
        'over', () async {
      final fetched = clock.toIso8601String();
      server.unreachable = true;
      for (final text in [
        'not json',
        '[1]',
        jsonEncode({
          'game': 'canyon',
          'values': {'speed': 9},
          'version': 3,
          'fetched': fetched,
        }),
        jsonEncode({
          'game': 'dustline',
          'values': [9],
          'version': 3,
          'fetched': fetched,
        }),
        jsonEncode({
          'game': 'dustline',
          'values': {'speed': 9},
          'version': 3,
        }),
      ]) {
        store.values[_kept] = text;
        final c = config(defaults: {'speed': 1});
        await c.start();
        expect(c.getInt('speed'), 1, reason: text);
        expect((c.version, c.lastFetched), (0, null), reason: text);
        await c.close();
      }
    });

    test('a store that fails doesn’t stop it', () async {
      server.set({'speed': 2});
      final c = config(sessions: _BrokenStore());
      await c.start();
      expect(c.getInt('speed'), 2);
      expect(await c.fetch(force: true), isFalse);
      await c.close();
    });
  });

  group('changes', () {
    test('say which keys a fetch changed, by content', () async {
      final c = config(
        defaults: {'speed': 1, 'event': false},
        minimumFetchInterval: Duration.zero,
      );
      final changes = <Set<String>>[];
      c.changes.listen(changes.add);

      server.set({
        'speed': 1,
        'table': {
          'a': [1, 2],
        },
      });
      expect(await c.fetch(), isTrue);
      await pumpEventQueue();
      expect(changes, [
        {'table'},
      ], reason: 'speed is as its default was');

      server.set({
        'speed': 1.0,
        'table': {
          'a': [1, 2.0],
        },
      });
      expect(await c.fetch(), isFalse);
      await pumpEventQueue();
      expect(changes, hasLength(1), reason: 'the same content');
      expect(c.version, 2);

      server.set({
        'speed': 2,
        'event': false,
        'table': {
          'a': [1, 2],
          'b': true,
        },
      });
      expect(await c.fetch(), isTrue);
      await pumpEventQueue();
      expect(changes.last, {'speed', 'table'});

      server.set({});
      expect(await c.fetch(), isTrue);
      await pumpEventQueue();
      expect(changes.last, {'speed', 'table'}, reason: 'back to the defaults');
      expect(c.getInt('speed'), 1);
      expect(c.has('table'), isFalse);
      expect(c.all, {'speed': 1, 'event': false});

      server.unreachable = true;
      await expectLater(c.fetch(), _refused(null));
      await pumpEventQueue();
      expect(changes, hasLength(3), reason: 'nothing from a failed fetch');
      await c.close();
    });
  });

  test('close ends changes, keeps a client it was given, and fetches '
      'nothing after', () async {
    final given = _Client(server.client);
    final c = config(client: given);
    await c.fetch();
    final done = expectLater(c.changes, emitsDone);
    await c.close();
    await done;
    expect(given.closed, isFalse);
    await expectLater(c.fetch(force: true), throwsStateError);
    await expectLater(c.start(), throwsStateError);
    await c.close();
    expect(server.calls, hasLength(1));

    final own = JustCloudRemoteConfig(
      game: 'dustline',
      apiUrl: 'https://data.example',
      store: store,
    );
    await own.close();
  });
}
