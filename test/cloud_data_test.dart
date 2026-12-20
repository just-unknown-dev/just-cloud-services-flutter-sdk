import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:just_cloud_services_flutter_sdk/just_cloud_services_flutter_sdk.dart';
import 'package:just_game_services/just_game_services.dart';

import 'fake_data.dart';
import 'fake_players.dart';

void main() {
  late FakePlayers players;
  late FakeData server;
  late JustCloudAuthProvider auth;
  late List<Duration> waits;

  DataApi api({http.Client? client}) => DataApi(
    auth,
    apiUrl: 'https://data.example',
    client: client ?? server.client,
    wait: (d) async => waits.add(d),
  );

  setUp(() async {
    players = FakePlayers();
    server = FakeData(players);
    waits = [];
    auth = JustCloudAuthProvider(
      game: 'dustline',
      apiUrl: 'https://players.example/',
      sessions: MemorySessionStore(),
      client: players.client,
    );
    await auth.signIn();
  });

  test('the player\'s data: set, get, versions, all or none, delete', () async {
    final data = JustCloudData.using(api());
    expect(await data.get('progress'), isNull);
    expect(await data.set('progress', {'level': 3}), 1);
    expect(await data.set('progress', {'level': 4}, ifVersion: 1), 2);
    final progress = (await data.get('progress'))!;
    expect(progress.value, {'level': 4});
    expect(progress.version, 2);
    expect(progress.updated, DateTime.utc(2026, 12, 11, 10));

    await expectLater(
      data.set('progress', {'level': 5}, ifVersion: 1),
      throwsA(
        isA<DataException>().having((e) => e.status, 'status', 409).having(
          (e) => e.versions,
          'versions',
          {'progress': 2},
        ),
      ),
    );
    expect(
      await data.setMany(
        {'a': 1, 'b': null},
        delete: ['progress'],
        ifVersions: {'a': 0, 'progress': 2},
      ),
      {'a': 1, 'b': 1, 'progress': 0},
    );
    expect((await data.getAll()).keys, unorderedEquals(['a', 'b']));
    await data.delete('a');
    expect((await data.getAll()).keys, ['b']);
    expect(server.calls.first, 'GET data?keys=progress');
  });

  test('more than 20 keys are read in turns', () async {
    final data = JustCloudData.using(api());
    final keys = [for (var i = 0; i < 45; i++) 'k$i'];
    await data.getAll(keys: [...keys, 'k0']);
    expect(server.calls.map((c) => c.split('%2C').length), [20, 20, 5]);
  });

  test('public data, read by any player, and the game\'s data', () async {
    final data = JustCloudData.using(api());
    await data.setPublic('card', {'title': 'Pilot'});
    final me = players.access.values.first;
    expect((await data.getPublic('me'))['card']!.value, {'title': 'Pilot'});
    expect((await data.getPublic(me))['card']!.version, 1);
    await data.deletePublic('card');
    expect(await data.getPublic('me'), isEmpty);

    server.gameData['tuning'] = (value: {'speed': 2}, version: 3);
    final game = await data.gameData();
    expect(game['tuning']!.value, {'speed': 2});
    expect(game['tuning']!.version, 3);
  });

  test(
    'a refused token is renewed once; a busy service is tried again',
    () async {
      final data = JustCloudData.using(api());
      // The access token stops working, as one past its hour does.
      players.access.clear();
      expect(await data.set('a', 1), 1);
      expect(
        players.calls.where((c) => c == 'POST session'),
        hasLength(1),
        reason: 'renewed with the kept session',
      );

      server.failNext.addAll([503, 503]);
      expect(await data.set('a', 2), 2);
      expect(waits, [const Duration(seconds: 1), const Duration(seconds: 2)]);

      server.failNext.addAll([503, 503, 503]);
      await expectLater(
        data.set('a', 3),
        throwsA(isA<DataException>().having((e) => e.status, 'status', 503)),
      );

      // A limit is a limit: not tried again.
      server.failNext.add(429);
      final before = server.calls.length;
      await expectLater(
        data.get('a'),
        throwsA(isA<DataException>().having((e) => e.status, 'status', 429)),
      );
      expect(server.calls.length, before + 1);
    },
  );

  test('a sign-in that can\'t be renewed is a PlayersException', () async {
    final data = JustCloudData.using(api());
    players.access.clear();
    players.sessions.clear();
    await expectLater(
      data.get('a'),
      throwsA(isA<PlayersException>().having((e) => e.status, 'status', 401)),
    );
    expect(auth.isSignedIn, isFalse);
  });

  test('an unreachable service, and no address', () async {
    final down = JustCloudData.using(
      api(client: MockClient((_) async => throw http.ClientException('down'))),
    );
    await expectLater(
      down.get('a'),
      throwsA(
        isA<DataException>()
            .having((e) => e.status, 'status', null)
            .having((e) => e.message, 'message', contains('Couldn’t reach')),
      ),
    );
    final nowhere = JustCloudData(auth, apiUrl: '');
    expect(() => nowhere.get('a'), throwsStateError);
  });

  test('names: the default, a chosen one, one refused', () async {
    final names = JustCloudNames.using(api());
    final me = players.access.values.first;
    final first = await names.name();
    expect(first.name, 'Player ${me.substring(0, 6).toUpperCase()}');
    expect(first.chosen, isFalse);
    final chosen = await names.setName('Ana Flyer');
    expect([chosen.name, chosen.chosen], ['Ana Flyer', true]);
    await expectLater(
      names.setName('A'),
      throwsA(isA<DataException>().having((e) => e.status, 'status', 400)),
    );
  });

  test(
    'leaderboards: boards, sending scores, the top, the player\'s place',
    () async {
      final boards = JustCloudLeaderboardProvider.using(api());
      server.board('high-scores');
      final me = players.access.values.first;
      server.scores['high-scores'] = {'a' * 26: 900, 'b' * 26: 500};

      final list = await boards.boards();
      expect(list.single.id, 'high-scores');
      expect(server.calls.last, 'GET boards?limit=100');
      expect(list.single.higherIsBetter, isTrue);
      expect(list.single.reset, 'daily');
      expect(list.single.ends, DateTime.utc(2026, 12, 12));

      final sent = await boards.submit('high-scores', 700);
      expect(
        [sent.improved, sent.best, sent.period],
        [true, 700, '2026-12-11'],
      );
      expect((await boards.submit('high-scores', 10)).improved, isFalse);

      final top = await boards.top('high-scores', limit: 2);
      expect(top.players, 3);
      expect(top.scores.map((r) => (r.rank, r.score)), [(1, 900), (2, 700)]);
      expect(top.scores[1].player, me);
      expect((await boards.previousTop('high-scores')).period, '2026-12-10');
      expect(
        server.calls.last,
        'GET boards/high-scores?period=previous&limit=10',
      );

      final mine = await boards.myScore('high-scores', around: 1);
      expect(mine.me!.rank, 2);
      expect(mine.above.single.score, 900);
      expect(mine.below.single.score, 500);

      await expectLater(
        boards.submit('high-scores', -1),
        throwsA(isA<DataException>().having((e) => e.status, 'status', 400)),
      );
      await expectLater(
        boards.top('nope'),
        throwsA(isA<DataException>().having((e) => e.status, 'status', 404)),
      );
    },
  );

  test(
    'leaderboards: a page at a time by ID; boards() follows the pages',
    () async {
      final boards = JustCloudLeaderboardProvider.using(api());
      for (var i = 0; i < 250; i++) {
        server.board('b${'$i'.padLeft(3, '0')}');
      }
      final first = await boards.boardsPage(limit: 100);
      expect(
        [first.boards.length, first.boards.first.id, first.next],
        [100, 'b000', 'b099'],
      );
      final last = await boards.boardsPage(after: 'b199', limit: 100);
      expect([last.boards.length, last.next], [50, null]);
      expect(server.calls.last, 'GET boards?limit=100&after=b199');

      final all = await boards.boards();
      expect(all.length, 250);
      expect(all.last.id, 'b249');
      expect(server.calls.where((c) => c.startsWith('GET boards?')).length, 5);
    },
  );

  test("it's the engine's LeaderboardManager's provider", () async {
    final boards = JustCloudLeaderboardProvider.using(api());
    server.board('high-scores');
    const definition = LeaderboardDefinition(id: 'high-scores');
    await boards.initialize();
    await boards.submitScore(definition, 1200);
    final entries = await boards.getTopScores(definition);
    expect(entries.single.score, 1200);
    expect(entries.single.rank, 1);
    expect(entries.single.displayName, startsWith('Player '));
    await boards.showLeaderboard(definition);
    await boards.dispose();
  });
}
