import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:just_cloud_services_flutter_sdk/just_cloud_services_flutter_sdk.dart';
import 'package:just_cloud_services_flutter_sdk/src/app_identity.dart';
import 'package:just_game_engine/just_game_engine.dart';
import 'package:just_game_services/just_game_services.dart';

import 'fake_data.dart';
import 'fake_players.dart';

/// An environment's game ID: its project's ID, "--" and its name
/// (docs/design/environments.md, "Names and IDs").
const _game = 'skyline-sprint--dev';

const _webApp = 'skyline-sprint--dev:web:d3vm3x9k2b';
const _devKey = 'jcs_DvW0DvW1DvW2DvW3DvW4DvW5DvW6DvW7';

/// dev's web app, from the fixture configure reads.
JustCloudOptions _devOptions() => JustCloudOptions.fromConfig(
  jsonDecode(
        File('test/configured/just_cloud_services.dev.json').readAsStringSync(),
      )
      as Map<String, dynamic>,
  appId: _webApp,
);

/// A client that keeps each request's method and address, and passes it on
/// to [to].
MockClient _through(http.Client to, List<String> urls) =>
    MockClient((req) async {
      urls.add('${req.method} ${req.url}');
      // A request a MockClient has can't be sent again: a copy.
      return http.Response.fromStream(
        await to.send(
          http.Request(req.method, req.url)
            ..headers.addAll(req.headers)
            ..bodyBytes = req.bodyBytes,
        ),
      );
    });

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late FakePlayers players;
  late FakeData server;

  setUp(() {
    // The web: a key goes alone, with nothing to read.
    debugPlatform = JustCloudPlatform.web;
    players = FakePlayers(game: _game);
    server = FakeData(players, game: _game);
    JustCloud.initialize(_devOptions());
  });

  tearDown(() {
    JustCloud.reset();
    debugResetAppIdentity();
  });

  test('a config whose game has "--" works with no other change', () {
    final options = _devOptions();
    expect(options.game, _game);
    expect(options.environment, 'dev');
    expect(options.apiKey, _devKey);
    final auth = JustCloudAuthProvider(sessions: MemorySessionStore());
    expect(auth.game, _game);
    expect(auth.apiKey, _devKey);
    // dev's key never goes to production's game, nor production's to dev.
    expect(
      JustCloudAuthProvider(
        game: 'skyline-sprint',
        sessions: MemorySessionStore(),
      ).apiKey,
      isNull,
    );
  });

  test(
    'the APIs\' paths are the environment\'s game\'s, with its key',
    () async {
      players
        ..requireKeys = true
        ..keys[_devKey] = const {};
      final urls = <String>[];
      final auth = JustCloudAuthProvider(
        sessions: MemorySessionStore(),
        client: _through(players.client, urls),
      );
      await auth.signIn();
      final data = JustCloudData(auth, client: _through(server.client, urls));
      await data.set('progress', {'level': 1});
      expect((await data.get('progress'))!.value, {'level': 1});

      expect(
        urls.first,
        'POST https://players.example.on.aws/v1/skyline-sprint--dev/anonymous',
      );
      expect(urls.length, greaterThan(2));
      for (final url in urls.skip(1)) {
        expect(
          url,
          matches(
            r'^(GET|PUT|POST) https://data\.example\.on\.aws/v1/'
            r'skyline-sprint--dev/',
          ),
        );
      }
      // The fakes take only their game's paths: these are the game's calls.
      expect(players.calls, ['POST anonymous']);
      expect(server.calls, everyElement(isNot(startsWith('/'))));
      expect(
        [...players.headers, ...server.headers].map((h) => h['x-just-key']),
        everyElement(_devKey),
      );
    },
  );

  test('what the device keeps is under the environment\'s game', () async {
    // The session.
    final sessions = MemorySessionStore();
    final auth = JustCloudAuthProvider(
      sessions: sessions,
      client: players.client,
    );
    await auth.signIn();
    expect(sessions.values.keys, ['just_cloud.skyline-sprint--dev.session']);

    // Queued events.
    final events = MemorySessionStore();
    final lifecycle = StreamController<AppLifecycleState>.broadcast();
    addTearDown(lifecycle.close);
    final analytics = JustCloudAnalytics.using(
      DataApi(auth, client: server.client, wait: (_) async {}),
      store: events,
      lifecycle: lifecycle.stream,
    );
    addTearDown(analytics.stop);
    analytics.logEvent('level_complete', {'level': 3});
    await pumpEventQueue();
    expect(events.values.keys, ['just_cloud.skyline-sprint--dev.events']);
    await analytics.flush();
    expect(server.calls, contains('POST events'));

    // Sync state.
    final kept = MemorySessionStore();
    final sync = JustCloudSync.using(
      DataApi(auth, client: server.client, wait: (_) async {}),
      store: kept,
    );
    final engine = Engine(
      config: EngineConfig(
        services: [
          CurrencyManager(storage: ServiceStorage.memory('environments')),
          sync,
        ],
      ),
    );
    addTearDown(engine.dispose);
    await engine.initialize();
    for (var i = 0; i < 100 && sync.loadedFor.value == null; i++) {
      await Future<void>.delayed(const Duration(milliseconds: 5));
    }
    expect(sync.loadedFor.value, auth.player.value?.id);
    expect(sync.error.value, isNull);
    expect(kept.values.keys, ['just_cloud.skyline-sprint--dev.sync']);
  });

  test('game files are at the environment\'s own address on Play', () {
    final files = JustCloudFiles();
    expect(files.game, _game);
    expect(
      files.baseUrl.toString(),
      'https://skyline-sprint--dev.play.justunknown.com/',
    );
    expect(
      files.url('levels/1.json').toString(),
      'https://skyline-sprint--dev.play.justunknown.com/files/levels/1.json',
    );
    files.dispose();
  });

  test('a Google sign-in\'s nonce is the environment\'s game\'s', () {
    expect(newNonce(_game), startsWith('skyline-sprint--dev.'));
  });
}
