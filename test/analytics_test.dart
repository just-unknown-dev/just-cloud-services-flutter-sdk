import 'dart:async';
import 'dart:convert';

import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:just_cloud_services_flutter_sdk/just_cloud_services_flutter_sdk.dart';
import 'package:just_game_engine/just_game_engine.dart';

import 'fake_data.dart';
import 'fake_players.dart';

Matcher _refused(int? status, [Object? message]) => throwsA(
  isA<DataException>()
      .having((e) => e.status, 'status', status)
      .having((e) => e.message, 'message', message ?? anything),
);

const _key = 'just_cloud.dustline.events';

/// A session store that can fail, as a locked or full one does.
class _FailingStore extends MemorySessionStore {
  var failing = false;

  @override
  Future<String?> read(String key) async {
    if (failing) throw Exception('The store failed for the test.');
    return super.read(key);
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late FakePlayers players;
  late FakeData server;
  late JustCloudAuthProvider auth;
  late MemorySessionStore store;
  late DateTime clock;
  late StreamController<AppLifecycleState> lifecycle;
  late List<JustCloudAnalytics> made;

  JustCloudAnalytics analytics({
    Duration flushEvery = const Duration(hours: 1),
    String apiUrl = 'https://data.example',
  }) {
    final a = JustCloudAnalytics.using(
      DataApi(auth, apiUrl: apiUrl, client: server.client, wait: (_) async {}),
      store: store,
      lifecycle: lifecycle.stream,
      now: () => clock,
      flushEvery: flushEvery,
    );
    made.add(a);
    return a;
  }

  /// Every event sent, in order.
  List<Map<String, Object?>> sent() => [
    for (final request in server.eventRequests) ...request,
  ];

  List<Object?> names() => [for (final e in sent()) e['name']];

  int posts() => server.calls.where((c) => c == 'POST events').length;

  setUp(() async {
    players = FakePlayers();
    server = FakeData(players);
    store = MemorySessionStore();
    clock = DateTime.utc(2026, 12, 15, 10);
    lifecycle = StreamController.broadcast();
    made = [];
    auth = JustCloudAuthProvider(
      game: 'dustline',
      apiUrl: 'https://players.example/',
      sessions: MemorySessionStore(),
      client: players.client,
    );
    await auth.signIn();
  });

  tearDown(() async {
    for (final a in made) {
      await a.stop();
    }
    await lifecycle.close();
  });

  test('logEvent refuses what the server would, and queues nothing', () {
    final a = analytics();
    for (final bad in ['', 'Level', '1st', 'has-dash', 'a' * 41, 'ünï']) {
      expect(() => a.logEvent(bad), _refused(400), reason: bad);
    }
    expect(
      () => a.logEvent('session_start'),
      _refused(400, contains('itself')),
    );
    expect(() => a.logEvent('session_end'), _refused(400));
    expect(
      () => a.logEvent('ok', {for (var i = 0; i < 11; i++) 'p$i': i}),
      _refused(400, contains('10 parameters')),
    );
    expect(() => a.logEvent('ok', {'Bad': 1}), _refused(400));
    expect(() => a.logEvent('ok', {'a' * 41: 1}), _refused(400));
    // A value that's refused isn't repeated: it could be personal data.
    expect(
      () => a.logEvent('ok', {'who': 'x' * 101}),
      _refused(400, isNot(contains('xxx'))),
    );
    for (final bad in <Object>[
      double.nan,
      double.infinity,
      [1],
      {'a': 1},
      DateTime(2026),
    ]) {
      expect(() => a.logEvent('ok', {'v': bad}), _refused(400), reason: '$bad');
    }
    // Control characters (line breaks and tabs too, and DEL), and halves of
    // a character, which the server refuses with the whole request.
    for (final bad in [
      'two\nlines',
      'tab\there',
      'nul\u0000',
      'unit\u001F',
      'del\u007F',
      'half\uD83D',
      '\uDE00half',
      'mid\uD83Dx',
    ]) {
      expect(
        () => a.logEvent('ok', {'v': bad}),
        _refused(400, contains('control character, or half of a character')),
        reason: bad,
      );
    }
    // Strings count characters (code points), not UTF-16 units.
    expect(() => a.logEvent('ok', {'v': '😀' * 101}), _refused(400));
    expect(a.queued, 0);

    // The most the rules allow.
    a.logEvent('a' * 40, {
      'b' * 40: 'x' * 100,
      'i': -3,
      'd': 2.5,
      'yes': true,
      'no': false,
      'empty': '',
      'emoji': '😀' * 100,
      'accents': 'café\u0080',
      for (var i = 0; i < 2; i++) 'p$i': i,
    });
    expect(a.queued, 1);
  });

  test('up to 100 events a request, with their times and params', () async {
    final a = analytics();
    a.logEvent('menu_open');
    for (var i = 0; i < 119; i++) {
      a.logEvent('kill', {'weapon': 'bow', 'n': i, 'boss': i == 0});
    }
    await a.flush();
    expect(server.eventRequests.map((r) => r.length), [100, 20]);
    expect(sent()[0], {'name': 'menu_open', 'at': '2026-12-15T10:00:00.000Z'});
    expect(sent()[1], {
      'name': 'kill',
      'at': '2026-12-15T10:00:00.000Z',
      'params': {'weapon': 'bow', 'n': 0, 'boss': true},
    });
    expect(a.queued, 0);
    expect(a.error.value, isNull);
    await pumpEventQueue();
    expect(await store.read(_key), isNull);
  });

  test('a request is at most 32 KB', () async {
    await auth.signOut(); // so nothing goes until flush
    final a = analytics();
    for (var i = 0; i < 100; i++) {
      a.logEvent('big', {for (var p = 0; p < 10; p++) 'param_$p': 'v' * 100});
    }
    await auth.signIn();
    await a.flush();
    expect(sent(), hasLength(100));
    expect(server.eventRequests.length, greaterThan(3));
    for (final request in server.eventRequests) {
      final bytes = utf8.encode(jsonEncode({'events': request})).length;
      expect(bytes, lessThanOrEqualTo(32 * 1024));
      // Full: one more would have been over.
      if (request != server.eventRequests.last) {
        final one = utf8.encode(jsonEncode(request.first)).length;
        expect(bytes + 1 + one, greaterThan(32 * 1024));
      }
    }
  });

  test('it sends once 50 are waiting, and every flushEvery', () async {
    final a = analytics();
    for (var i = 0; i < 49; i++) {
      a.logEvent('tick');
    }
    await pumpEventQueue();
    expect(server.eventRequests, isEmpty);
    a.logEvent('tick');
    await pumpEventQueue();
    expect(server.eventRequests.single, hasLength(50));

    final timed = analytics(flushEvery: const Duration(milliseconds: 20));
    await timed.start();
    timed.logEvent('tock');
    await Future<void>.delayed(const Duration(milliseconds: 100));
    expect(server.eventRequests.last.map((e) => e['name']), [
      'session_start',
      'tock',
    ]);
  });

  test(
    'the queue is kept on the device, and goes with the next start',
    () async {
      await auth.signOut();
      final a = analytics();
      a.logEvent('one', {'x': 1});
      a.logEvent('two');
      await a.flush();
      expect(server.calls, isEmpty, reason: 'no player signed in');
      await pumpEventQueue();
      final kept = jsonDecode((await store.read(_key))!) as List;
      expect(kept.map((e) => e['name']), ['one', 'two']);
      expect(kept.first, {
        'name': 'one',
        'at': '2026-12-15T10:00:00.000Z',
        'params': {'x': 1},
      });

      // The next run.
      await auth.signIn();
      final b = analytics();
      await b.start();
      expect(b.queued, 3);
      await b.flush();
      expect(names(), ['one', 'two', 'session_start']);
      await pumpEventQueue();
      expect(await store.read(_key), isNull);
    },
  );

  test(
    'kept events that are unreadable or break the rules are dropped',
    () async {
      await store.write(
        _key,
        jsonEncode([
          {'name': 'Bad', 'at': '2026-12-15T09:00:00.000Z'},
          {'name': 'no_time'},
          {
            'name': 'bad_value',
            'at': '2026-12-15T09:00:00.000Z',
            'params': {'v': null},
          },
          {
            'name': 'control',
            'at': '2026-12-15T09:00:00.000Z',
            'params': {'v': 'a\u0000b'},
          },
          5,
          {
            'name': 'good',
            'at': '2026-12-15T09:00:00.000Z',
            'params': {'v': 'a'},
          },
        ]),
      );
      final a = analytics();
      await a.flush();
      expect(names(), ['good']);
      expect(sent().single['at'], '2026-12-15T09:00:00.000Z');
      await pumpEventQueue();

      await store.write(_key, 'not json');
      final b = analytics();
      b.logEvent('after');
      await b.flush();
      expect(names().last, 'after');
    },
  );

  test('at most 1,000 are kept, the oldest dropped', () async {
    await auth.signOut();
    final a = analytics();
    for (var i = 0; i < 1005; i++) {
      a.logEvent('e', {'i': i});
    }
    expect(a.queued, 1000);
    await pumpEventQueue();
    final kept = jsonDecode((await store.read(_key))!) as List;
    expect(kept, hasLength(1000));
    expect((kept.first as Map)['params'], {'i': 5});
  });

  test('a failed send keeps the events; a bad batch is dropped', () async {
    final a = analytics();
    a.logEvent('one');
    server.failNext.addAll([503, 503, 503]);
    await a.flush();
    expect(a.queued, 1);
    expect(a.error.value!.status, 503);
    expect(a.stopped, isFalse);
    await a.flush();
    expect(names(), ['one']);
    expect(a.error.value, isNull);

    a.logEvent('two');
    server.failNext.add(400);
    await a.flush();
    expect(a.queued, 0, reason: 'sending it again would be refused again');
    expect(a.error.value!.status, 400);
    a.logEvent('three');
    server.failNext.add(413);
    await a.flush();
    expect(a.queued, 0);
    a.logEvent('four');
    await a.flush();
    expect(names(), ['one', 'four']);
  });

  test('it stops for the run when Analytics is off', () async {
    server.analyticsOn = false;
    final a = analytics();
    await a.start();
    a.logEvent('one');
    await a.flush();
    expect(a.stopped, isTrue);
    expect(a.error.value!.status, 403);
    expect(a.error.value!.message, contains('Analytics is off'));
    expect(posts(), 1);

    a.logEvent('two'); // dropped
    for (var i = 0; i < 60; i++) {
      a.logEvent('more');
    }
    lifecycle.add(AppLifecycleState.paused);
    await pumpEventQueue();
    await a.flush();
    expect(posts(), 1);
    expect(a.queued, 2, reason: 'those queued before stay for the next start');
    await a.stop();

    server.analyticsOn = true;
    final b = analytics();
    await b.start();
    await b.flush();
    expect(names(), ['session_start', 'one', 'session_start']);
  });

  test(
    'flush never throws, and stop always finishes, whatever fails',
    () async {
      final sessions = _FailingStore();
      final flaky = JustCloudAuthProvider(
        game: 'dustline',
        apiUrl: 'https://players.example/',
        sessions: sessions,
        client: players.client,
      );
      await flaky.signIn();
      JustCloudAnalytics make() {
        final a = JustCloudAnalytics.using(
          DataApi(
            flaky,
            apiUrl: 'https://data.example',
            client: server.client,
            wait: (_) async {},
          ),
          store: store,
          lifecycle: lifecycle.stream,
          now: () => clock,
        );
        made.add(a);
        return a;
      }

      final a = make();
      await a.start();
      a.logEvent('one');
      // The token is refused, and renewing it reads the session store, which
      // fails: not a PlayersException.
      players.access.clear();
      sessions.failing = true;
      await a.flush();
      expect(a.queued, 2, reason: 'the batch is kept');
      expect(a.error.value!.status, isNull);
      expect(a.stopped, isFalse);

      // Sends it makes by itself don't throw either: an uncaught error would
      // fail the test.
      lifecycle.add(AppLifecycleState.hidden);
      await pumpEventQueue();
      lifecycle.add(AppLifecycleState.resumed);
      await pumpEventQueue();
      await a.stop();
      await pumpEventQueue();
      final kept = jsonDecode((await store.read(_key))!) as List;
      expect(kept.map((e) => e['name']), [
        'session_start',
        'one',
        'session_end',
        'session_end',
      ]);
      expect(server.eventRequests, isEmpty);

      // With the store working again, they go with the next start.
      sessions.failing = false;
      final b = make();
      await b.start();
      await b.flush();
      expect(names(), [
        'session_start',
        'one',
        'session_end',
        'session_end',
        'session_start',
      ]);
    },
  );

  test('no data API address: it stops quietly', () async {
    final a = analytics(apiUrl: '');
    a.logEvent('one');
    await a.flush();
    expect(a.stopped, isTrue);
  });

  test('a day\'s limit keeps the queue and sends nothing until the next UTC '
      'day', () async {
    final morning = DateTime.utc(2026, 12, 15, 10);
    for (final limit in [
      FakeData.playerDayLimit,
      FakeData.networkDayLimit,
      FakeData.gameDayLimit,
    ]) {
      server.calls.clear();
      server.eventRequests.clear();
      clock = morning;
      server.eventsLimited = limit;
      final a = analytics();
      a.logEvent('one');
      await a.flush();
      expect(posts(), 1, reason: limit);
      expect(a.retryAt, DateTime.utc(2026, 12, 16));
      expect(a.error.value!.message, limit);

      // Not minutes later, nor in the day's last second, however many wait.
      for (final later in const [
        Duration(minutes: 1),
        Duration(minutes: 31),
        Duration(hours: 13, minutes: 59, seconds: 59),
      ]) {
        clock = morning.add(later);
        for (var j = 0; j < 50; j++) {
          a.logEvent('more');
        }
        await pumpEventQueue();
        await a.flush();
      }
      expect(posts(), 1);
      expect(a.queued, 151);

      clock = DateTime.utc(2026, 12, 16);
      server.eventsLimited = null;
      await a.flush();
      expect(a.queued, 0);
      expect(a.retryAt, isNull);
      expect(sent(), hasLength(151));
      await pumpEventQueue(); // the emptied queue is saved
    }
  });

  test("a day's limit is known by its code, whatever its words", () async {
    clock = DateTime.utc(2026, 12, 15, 10);
    server.eventsLimited = 'Reworded: no more events today.';
    server.eventsLimitedCode = 'events-daily-limit';
    final a = analytics();
    a.logEvent('one');
    await a.flush();
    expect(a.retryAt, DateTime.utc(2026, 12, 16));
    expect(a.error.value!.code, 'events-daily-limit');

    // Any other 429's code: a minute's wait.
    server.eventsLimited = FakeData.burstLimit;
    server.eventsLimitedCode = 'too-many-requests';
    final b = analytics();
    b.logEvent('one');
    await b.flush();
    expect(b.retryAt, clock.add(JustCloudAnalytics.firstBackoff));
  });

  test('any other 429 waits a minute, then twice as long each time, up to '
      'half an hour', () async {
    server.eventsLimited = FakeData.burstLimit;
    final a = analytics();
    a.logEvent('one');
    final waits = <int>[];
    var at = clock;
    for (var i = 0; i < 7; i++) {
      await a.flush();
      expect(posts(), i + 1);
      final retryAt = a.retryAt!;
      waits.add(retryAt.difference(clock).inMinutes);
      // Nothing goes until then, however many are waiting.
      clock = retryAt.subtract(const Duration(seconds: 1));
      for (var j = 0; j < 50; j++) {
        a.logEvent('more');
      }
      await pumpEventQueue();
      await a.flush();
      expect(posts(), i + 1);
      clock = retryAt;
      at = clock;
    }
    expect(waits, [1, 2, 4, 8, 16, 30, 30]);
    expect(a.error.value!.status, 429);
    expect(a.queued, 351);

    server.eventsLimited = null;
    clock = at;
    await a.flush();
    expect(a.queued, 0);
    expect(a.retryAt, isNull);
    expect(a.error.value, isNull);
    expect(names().first, 'one');
  });

  test('sessions: start, background, back within 30 minutes, back after, '
      'stop', () async {
    final a = analytics();
    await a.start();
    expect(a.queued, 1);

    clock = clock.add(const Duration(seconds: 90));
    lifecycle.add(AppLifecycleState.inactive); // still in sight
    lifecycle.add(AppLifecycleState.hidden);
    lifecycle.add(AppLifecycleState.paused); // already in the background
    await pumpEventQueue();
    // Going to the background sends what's waiting.
    expect(server.eventRequests.single, [
      {'name': 'session_start', 'at': '2026-12-15T10:00:00.000Z'},
      {
        'name': 'session_end',
        'at': '2026-12-15T10:01:30.000Z',
        'params': {'seconds': 90},
      },
    ]);

    clock = clock.add(const Duration(minutes: 10));
    lifecycle.add(AppLifecycleState.resumed); // the same session
    await pumpEventQueue();
    clock = clock.add(const Duration(seconds: 30));
    lifecycle.add(AppLifecycleState.paused);
    await pumpEventQueue();

    clock = clock.add(const Duration(minutes: 31));
    lifecycle.add(AppLifecycleState.resumed); // a new session
    await pumpEventQueue();
    clock = clock.add(const Duration(milliseconds: 5400));
    await a.stop();

    expect(
      [for (final e in sent()) (e['name'], (e['params'] as Map?)?['seconds'])],
      [
        ('session_start', null),
        ('session_end', 90),
        ('session_end', 30),
        ('session_start', null),
        ('session_end', 5),
      ],
    );
    expect(sent()[3]['at'], '2026-12-15T10:43:00.000Z');
    expect(a.queued, 0);
  });

  test("an engine service that follows the app's lifecycle", () async {
    final a = JustCloudAnalytics(
      auth,
      apiUrl: 'https://data.example',
      client: server.client,
      store: store,
    );
    final engine = Engine(config: EngineConfig(services: [a]));
    addTearDown(engine.dispose);
    await engine.initialize();
    expect(a.queued, 1);
    await a.start(); // once
    expect(a.queued, 1);

    final binding = TestWidgetsFlutterBinding.instance;
    binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
    await pumpEventQueue();
    expect(names(), ['session_start', 'session_end']);
    binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);

    // Back within 30 minutes: the same session, ended when the engine stops.
    await engine.dispose();
    expect(names(), ['session_start', 'session_end', 'session_end']);
    await a.stop(); // once
    expect(posts(), 2);
  });
}
