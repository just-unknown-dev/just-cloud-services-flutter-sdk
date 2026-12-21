import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:just_cloud_services_flutter_sdk/just_cloud_services_flutter_sdk.dart';

import 'fake_players.dart';

/// The economy's routes as the data API answers them, with one player's
/// wallet: coins (start 100), a potion for 30 coins, a daily bonus.
class FakeEconomy {
  FakeEconomy(this.players);

  final FakePlayers players;
  final calls = <String>[];
  final bodies = <Object?>[];
  var coins = 100;
  var potions = 0;
  var earned = 0;
  final redeemed = <String>{};

  /// The next calls are answered with these (status, code), in turn.
  final failNext = <(int, String?)>[];

  late final client = MockClient((req) async {
    final rest = req.url.path.replaceFirst('/v1/dustline/', '');
    calls.add('${req.method} $rest');
    bodies.add(req.body.isEmpty ? null : jsonDecode(req.body));
    if (failNext.isNotEmpty) {
      final (status, code) = failNext.removeAt(0);
      return _json(status, {
        'errors': ['Refused for the test.'],
        'code': ?code,
      });
    }
    final bearer = req.headers['authorization']?.replaceFirst('Bearer ', '');
    if (players.access[bearer] == null) {
      return _json(401, {
        'errors': ['Your sign-in has expired.'],
      });
    }
    final body = bodies.last as Map<String, Object?>?;
    switch ((req.method, rest.split('/'))) {
      case ('GET', ['economy']):
        return _json(200, {
          'currencies': [
            {
              'id': 'coins',
              'name': 'Coins',
              'icon': 'icons/coin.png',
              'max': 1000,
              'balance': coins,
            },
            {
              'id': 'gems',
              'name': 'Gems',
              'icon': null,
              'max': 50,
              'balance': 0,
            },
          ],
          'items': [
            {
              'id': 'potion',
              'name': 'Potion',
              'description': 'Heals 50',
              'icon': null,
              'kind': 'consumable',
              'max': 5,
              'prices': {'coins': 30},
              'held': potions,
            },
            {
              'id': 'crown',
              'name': 'Crown',
              'description': '',
              'icon': null,
              'kind': 'durable',
              'max': 1,
              'prices': <String, int>{},
              'held': 0,
            },
          ],
          'earn': [
            {
              'id': 'daily',
              'name': 'Daily bonus',
              'currency': 'coins',
              'amount': 50,
              'perDay': 1,
              'every': 60,
              'today': earned,
              'next': earned > 0 ? '2026-12-23T00:00:00Z' : null,
            },
          ],
          'products': [
            {
              'store': 'play',
              'sku': 'coins.1000',
              'name': '1,000 coins',
              'kind': 'consumable',
              'grants': {
                'currencies': {'coins': 1000},
                'items': <String, int>{},
              },
            },
            {
              'store': 'appstore',
              'sku': 'crown',
              'name': 'Crown',
              'kind': 'durable',
              'grants': {
                'currencies': <String, int>{},
                'items': {'crown': 1},
              },
            },
          ],
          'account': '4f1c2a90-6b3e-8d21-9a40-5e7c13f2b8d6',
        });
      case ('POST', ['economy', 'buy', 'potion']):
        final n = body!['quantity'] as int;
        if (coins < 30 * n) return _refused(409, 'not-enough');
        coins -= 30 * n;
        potions += n;
        return _json(200, {
          'balances': {'coins': coins},
          'items': {'potion': potions},
        });
      case ('POST', ['economy', 'use', 'potion']):
        potions -= body!['quantity'] as int;
        return _json(200, {
          'balances': <String, int>{},
          'items': {'potion': potions},
        });
      case ('POST', ['economy', 'earn', 'daily']):
        if (earned > 0) return _refused(429, 'earn-limit');
        earned++;
        coins += 50;
        return _json(200, {
          'balances': {'coins': coins},
          'items': <String, int>{},
          'granted': 50,
          'today': 1,
        });
      case ('POST', ['economy', 'purchases']):
        final proof = '${body!['token'] ?? body['transaction']}';
        if (!redeemed.add(proof)) {
          return _json(200, {
            'already': true,
            'granted': {
              'currencies': {'coins': 1000},
              'items': <String, int>{},
            },
            'balances': <String, int>{},
            'items': <String, int>{},
            'test': true,
          });
        }
        coins += 1000;
        return _json(200, {
          'already': false,
          'granted': {
            'currencies': {'coins': 1000},
            'items': <String, int>{},
          },
          'balances': {'coins': coins},
          'items': <String, int>{},
          'test': true,
        });
    }
    return _json(404, {
      'errors': ['No such route.'],
    });
  });

  http.Response _refused(int status, String code) => _json(status, {
    'errors': ['Refused.'],
    'code': code,
  });

  static http.Response _json(int status, Object body) => http.Response(
    jsonEncode(body),
    status,
    headers: {'content-type': 'application/json'},
  );
}

void main() {
  late FakePlayers players;
  late FakeEconomy server;
  late JustCloudEconomy economy;
  final waits = <Duration>[];

  setUp(() async {
    players = FakePlayers();
    server = FakeEconomy(players);
    waits.clear();
    final auth = JustCloudAuth(
      game: 'dustline',
      apiUrl: 'https://players.example/',
      sessions: MemorySessionStore(),
      client: players.client,
    );
    await auth.signIn();
    economy = JustCloudEconomy.using(
      DataApi(
        auth,
        apiUrl: 'https://data.example',
        client: server.client,
        wait: (d) async => waits.add(d),
      ),
    );
  });

  test('wallet: the catalog in order, with the player\'s balances, items, '
      'earn rules and the account for the stores', () async {
    final wallet = await economy.wallet();
    expect(wallet.currencies.map((c) => [c.id, c.balance, c.max]), [
      ['coins', 100, 1000],
      ['gems', 0, 50],
    ]);
    expect(wallet.currencies.first.icon, 'icons/coin.png');
    final potion = wallet.items.first;
    expect(
      [potion.kind, potion.max, potion.prices, potion.forSale, potion.held],
      [
        CloudItemKind.consumable,
        5,
        {'coins': 30},
        true,
        0,
      ],
    );
    expect(wallet.items.last.kind, CloudItemKind.durable);
    expect(wallet.items.last.forSale, isFalse);
    final daily = wallet.earn.single;
    expect(
      [daily.amount, daily.perDay, daily.every],
      [50, 1, const Duration(minutes: 1)],
    );
    expect(daily.canEarn(), isTrue);
    expect(wallet.balance('coins'), 100);
    expect(wallet.balance('silver'), 0);
    expect(wallet.held('potion'), 0);
    expect(wallet.skus(CloudStore.play), {'coins.1000'});
    expect(wallet.product(CloudStore.appStore, 'crown')!.grants.items, {
      'crown': 1,
    });
    expect(wallet.product(CloudStore.play, 'crown'), isNull);
    expect(wallet.account, '4f1c2a90-6b3e-8d21-9a40-5e7c13f2b8d6');
    expect(server.calls, ['GET economy']);
  });

  test('buy and use: the new balances; a refusal says why', () async {
    final bought = await economy.buy('potion', quantity: 3);
    expect(bought.balances, {'coins': 10});
    expect(bought.items, {'potion': 3});
    expect(server.bodies.last, {'quantity': 3});
    expect(
      () => economy.buy('potion'),
      throwsA(
        isA<DataException>()
            .having((e) => e.status, 'status', 409)
            .having((e) => e.code, 'code', 'not-enough'),
      ),
    );
    expect((await economy.use('potion', quantity: 2)).items, {'potion': 1});
    expect(server.calls.last, 'POST economy/use/potion');
  });

  test('a quantity out of range is refused before it\'s sent', () async {
    for (final quantity in [0, -1, 1001]) {
      await expectLater(
        economy.buy('potion', quantity: quantity),
        throwsA(isA<DataException>().having((e) => e.status, 'status', 400)),
      );
    }
    expect(server.calls, isEmpty);
  });

  test(
    'earn: what it granted; the day\'s limit, and when it\'s next allowed',
    () async {
      final earned = await economy.earn('daily');
      expect(
        [earned.granted, earned.today, earned.balances['coins']],
        [50, 1, 150],
      );
      await expectLater(
        economy.earn('daily'),
        throwsA(
          isA<DataException>().having((e) => e.code, 'code', 'earn-limit'),
        ),
      );
      final rule = (await economy.wallet()).earn.single;
      expect(rule.canEarn(DateTime.utc(2026, 12, 22, 12)), isFalse);
      expect(rule.next, DateTime.utc(2026, 12, 23));
    },
  );

  test(
    'purchases: Play and the App Store send their proofs; granted once',
    () async {
      final play = await economy.redeemPlay(
        packageName: 'com.example.dustline',
        token: 'tok-1',
      );
      expect(server.bodies.last, {
        'store': 'play',
        'packageName': 'com.example.dustline',
        'token': 'tok-1',
      });
      expect(
        [play.already, play.granted.currencies, play.balances, play.test],
        [
          false,
          {'coins': 1000},
          {'coins': 1100},
          true,
        ],
      );
      final again = await economy.redeemPlay(
        packageName: 'com.example.dustline',
        token: 'tok-1',
      );
      expect([again.already, again.balances], [true, <String, int>{}]);
      await economy.redeemAppStore('a.b.c');
      expect(server.bodies.last, {'store': 'appstore', 'transaction': 'a.b.c'});
      expect(server.calls.last, 'POST economy/purchases');
    },
  );

  test('a purchase the store couldn\'t check is not sent again at once, as '
      'other busy calls are', () async {
    server.failNext.add((503, 'store-off'));
    await expectLater(
      economy.redeemPlay(packageName: 'com.example.dustline', token: 'x'),
      throwsA(
        isA<DataException>()
            .having((e) => e.status, 'status', 503)
            .having((e) => e.code, 'code', 'store-off'),
      ),
    );
    expect(server.calls, ['POST economy/purchases']);
    expect(waits, isEmpty);
    server.failNext.add((503, null));
    expect((await economy.wallet()).balance('coins'), 100);
    expect(waits, hasLength(1), reason: 'the wallet is tried again');
  });
}
