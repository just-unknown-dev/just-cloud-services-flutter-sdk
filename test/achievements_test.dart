import 'package:flutter_test/flutter_test.dart';
import 'package:just_cloud_services_flutter_sdk/just_cloud_services_flutter_sdk.dart';

import 'fake_data.dart';
import 'fake_players.dart';

void main() {
  late FakePlayers players;
  late FakeData server;
  late JustCloudAchievements achievements;

  setUp(() async {
    players = FakePlayers();
    server = FakeData(players);
    final auth = JustCloudAuth(
      game: 'dustline',
      apiUrl: 'https://players.example/',
      sessions: MemorySessionStore(),
      client: players.client,
    );
    await auth.signIn();
    achievements = JustCloudAchievements.using(
      DataApi(auth, apiUrl: 'https://data.example', client: server.client),
    );
    server
      ..achievement('first-win', name: 'First win', points: 10)
      ..achievement(
        'collector',
        name: 'Collector',
        goal: 100,
        points: 20,
        icon: 'icons/coin.png',
      )
      ..achievement('secret', name: 'Secret', hidden: true);
  });

  test('all: in order, with the player\'s progress; hidden ones counted '
      'until unlocked', () async {
    final list = await achievements.all();
    expect(list.achievements.map((a) => a.id), ['first-win', 'collector']);
    expect(list.hidden, 1);
    final collector = list.achievements[1];
    expect(
      [collector.goal, collector.points, collector.icon, collector.progress],
      [100, 20, 'icons/coin.png', 0],
    );
    expect(collector.unlocked, isFalse);
    expect(collector.fraction, 0);
    expect(await achievements.mine(), isEmpty);
    expect(server.calls, ['GET achievements', 'GET achievements']);
  });

  test('progress rises to the goal, and unlocks there once', () async {
    final step = await achievements.progress('collector', 40);
    expect([step.achievement.progress, step.unlockedNow], [40, false]);
    expect(step.achievement.fraction, 0.4);
    final less = await achievements.progress('collector', 10);
    expect(less.achievement.progress, 40, reason: 'never down');
    final done = await achievements.progress('collector', 250);
    expect(
      [done.achievement.progress, done.achievement.unlocked, done.unlockedNow],
      [100, true, true],
    );
    expect(done.achievement.unlockedAt, DateTime.utc(2026, 12, 11, 10));
    final again = await achievements.unlock('collector');
    expect(again.unlockedNow, isFalse);
    expect(server.calls.last, 'POST achievements/collector');
  });

  test('unlock, a hidden one shown once unlocked, and the points', () async {
    expect((await achievements.unlock('first-win')).unlockedNow, isTrue);
    expect((await achievements.unlock('secret')).unlockedNow, isTrue);
    final list = await achievements.all();
    expect(list.hidden, 0);
    expect(list.achievements.last.hidden, isTrue);
    expect(list.unlocked.map((a) => a.id), ['first-win', 'secret']);
    expect(list.points, 10);
    expect((await achievements.mine()).length, 2);
  });

  test('a reward: what it gives, and what the unlock paid, once', () async {
    server.achievements['treasure'] = {
      'id': 'treasure',
      'name': 'Treasure',
      'description': '',
      'goal': 1,
      'points': 0,
      'icon': null,
      'reward': {
        'currencies': {'coins': 50},
        'items': {'potion': 2},
      },
    };
    final listed = (await achievements.all()).achievements;
    expect(listed.first.reward, isNull);
    final treasure = listed.singleWhere((a) => a.id == 'treasure');
    expect(treasure.reward!.currencies, {'coins': 50});
    expect(treasure.reward!.items, {'potion': 2});

    final won = await achievements.unlock('treasure');
    expect(won.unlockedNow, isTrue);
    expect(won.reward!.granted.currencies, {'coins': 50});
    expect(won.reward!.balances, {'coins': 150});
    expect(won.reward!.items, {'potion': 2});
    final again = await achievements.unlock('treasure');
    expect((again.unlockedNow, again.reward), (false, null));
  });

  test('refusals: a bad number, an unknown achievement, too soon', () async {
    await expectLater(
      achievements.progress('collector', -1),
      throwsA(isA<DataException>().having((e) => e.status, 'status', 400)),
    );
    await expectLater(
      achievements.unlock('nope'),
      throwsA(isA<DataException>().having((e) => e.status, 'status', 404)),
    );
    server.failNextWith.add((
      429,
      'Progress on Collector changes at most once a second: wait and send '
          'it again.',
    ));
    await expectLater(
      achievements.progress('collector', 5),
      throwsA(isA<DataException>().having((e) => e.status, 'status', 429)),
    );
  });

  test('an ID is sent as one path segment', () async {
    expect(achievements.auth.game, 'dustline');
    await expectLater(
      achievements.unlock('a/b'),
      throwsA(isA<DataException>()),
    );
    expect(server.calls.last, 'POST achievements/a%2Fb');
  });
}
