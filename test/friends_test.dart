import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:just_cloud_services_flutter_sdk/just_cloud_services_flutter_sdk.dart';

import 'fake_data.dart';
import 'fake_players.dart';

void main() {
  late FakePlayers players;
  late FakeData server;
  late JustCloudAuthProvider auth;
  late Map<String, String> ids;

  DataApi api({http.Client? client}) => DataApi(
    auth,
    apiUrl: 'https://data.example',
    client: client ?? server.client,
    wait: (_) async {},
  );

  JustCloudFriends friends() => JustCloudFriends.using(api());

  /// The data API's social calls, and friends boards'.
  List<String> calls() => [
    for (final c in server.calls)
      if (c.split(' ')[1].startsWith('social') ||
          c.split(' ')[1].split('?').first.endsWith('/friends'))
        c,
  ];

  /// A [DataException] with [status] and [code].
  Matcher refused(int status, [String? code]) => throwsA(
    isA<DataException>()
        .having((e) => e.status, 'status', status)
        .having((e) => e.code, 'code', code),
  );

  /// Signs in as [name], who chose that name, signing them up the first
  /// time: their ID.
  Future<String> signInAs(String name) async {
    await auth.signOut();
    if (ids[name] case final id?) {
      await auth.signInWithUsername(name, 'password $name');
      return id;
    }
    await auth.signUpWithUsername(name, 'password $name');
    final id = ids[name] = auth.player.value!.id;
    server.names[id] = name;
    return id;
  }

  /// A well-shaped ID nobody signed up with, which the server takes.
  String stranger(int i) => 'z${'$i'.padLeft(25, '0')}';

  Future<CommunityGame> publishGame(String title) =>
      JustCloudCommunity.using(api()).publish(
        title: title,
        content: {
          'levels': [{}],
        },
        terms: JustCloudCommunity.terms,
      );

  setUp(() async {
    players = FakePlayers();
    server = FakeData(players);
    auth = JustCloudAuthProvider(
      game: 'dustline',
      apiUrl: 'https://players.example/',
      sessions: MemorySessionStore(),
      client: players.client,
    );
    ids = {};
  });

  test('follows: following and followers on each side, as each sees the '
      'other, and unfollowing', () async {
    final ana = await signInAs('Ana');
    final bram = await signInAs('Bram');
    final f = friends();
    expect(f.canUse, isTrue);
    expect(await f.follow(ana), isTrue);
    expect(calls(), ['PUT social/follows/$ana']);
    expect(await f.follow(ana), isTrue, reason: 'again changes nothing');

    final following = await f.following();
    expect(calls().last, 'GET social/follows');
    final followed = following.players.single;
    expect((followed.player, followed.name), (ana, 'Ana'));
    expect(followed.at, DateTime.utc(2026, 12, 20, 10));
    expect(following.next, isNull);
    expect((await f.followers()).players, isEmpty);

    await signInAs('Ana');
    final followers = await f.followers();
    expect(calls().last, 'GET social/followers');
    expect(followers.players.single.player, bram);
    expect(followers.players.single.name, 'Bram');
    final seen = await f.player(bram);
    expect(calls().last, 'GET social/players/$bram');
    expect((seen.player, seen.name), (bram, 'Bram'));
    expect(
      (seen.followerCount, seen.followingCount, seen.friendCount),
      (0, 1, 0),
    );
    expect(
      (
        seen.following,
        seen.followedBy,
        seen.friend,
        seen.request,
        seen.blocked,
      ),
      (false, true, false, null, false),
    );

    await signInAs('Bram');
    expect((await f.player(ana)).following, isTrue);
    expect(await f.unfollow(ana), isFalse);
    expect(calls().last, 'DELETE social/follows/$ana');
    expect(await f.unfollow(ana), isFalse, reason: 'nothing to undo');
    expect((await f.following()).players, isEmpty);
  });

  test("counts: the player's own, and the limits", () async {
    final ana = await signInAs('Ana');
    await signInAs('Bram');
    final f = friends();
    await f.follow(ana);
    await f.request(ana);
    await f.follow(stranger(1));
    await f.request(stranger(2));
    await f.block(stranger(3));
    final mine = await f.counts();
    expect(calls().last, 'GET social');
    expect(
      (
        mine.following,
        mine.followers,
        mine.friends,
        mine.requestsIn,
        mine.requestsOut,
        mine.blocks,
      ),
      (2, 0, 0, 0, 2, 1),
    );
    expect(mine.limits['following'], JustCloudFriends.maxFollows);
    expect(mine.limits['friends'], JustCloudFriends.maxFriends);

    await signInAs('Ana');
    final hers = await f.counts();
    expect(
      (hers.following, hers.followers, hers.requestsIn, hers.requestsOut),
      (0, 1, 1, 0),
    );

    final bare = SocialCounts.fromJson({
      'following': 3,
      'limits': {'following': 2000, 'note': 'not a number'},
    });
    expect((bare.following, bare.followers, bare.blocks), (3, 0, 0));
    expect(bare.limits, {'following': 2000});
  });

  test('players, pages and friends boards as the data API sends them', () {
    PlayerRelation relation(Object? request) => PlayerRelation.fromJson({
      'player': 'p1',
      'name': 'Ana',
      'followers': 4,
      'following': 5,
      'friends': 6,
      'relation': {
        'following': true,
        'followedBy': true,
        'friend': false,
        'request': request,
        'blocked': false,
      },
    });
    final incoming = relation('in');
    expect((incoming.player, incoming.name), ('p1', 'Ana'));
    expect(
      (incoming.followerCount, incoming.followingCount, incoming.friendCount),
      (4, 5, 6),
    );
    expect(
      (incoming.following, incoming.followedBy, incoming.friend),
      (true, true, false),
    );
    expect(incoming.request, FriendRequestDirection.incoming);
    expect(relation('out').request, FriendRequestDirection.outgoing);
    expect(relation(null).request, isNull);
    expect(relation('sideways').request, isNull);
    final empty = PlayerRelation.fromJson(const {});
    expect(
      (empty.following, empty.blocked, empty.request),
      (false, false, null),
    );

    final page = SocialPage.fromJson({
      'players': [
        {'player': 'p1', 'name': 'Ana', 'at': '2026-12-20T10:00:00.000Z'},
        'not a player',
      ],
      'next': '',
    });
    expect(page.players.single.player, 'p1');
    expect(page.players.single.at, DateTime.utc(2026, 12, 20, 10));
    expect(page.next, isNull, reason: 'an empty next is the last page');

    final scores = {
      'period': '2026-12-11',
      'friends': 2,
      'scores': [
        {
          'rank': 1,
          'player': 'p1',
          'name': 'Ana',
          'score': 90,
          'at': '2026-12-11T10:00:00.000Z',
        },
      ],
    };
    final board = FriendsBoard.fromJson({
      ...scores,
      'board': 'high-scores',
    }, board: 'asked');
    expect(
      (board.board, board.period, board.friends),
      ('high-scores', '2026-12-11', 2),
    );
    final row = board.scores.single;
    expect((row.rank, row.player, row.name, row.score), (1, 'p1', 'Ana', 90));
    expect(row.at, DateTime.utc(2026, 12, 11, 10));
    expect(
      FriendsBoard.fromJson({
        ...scores,
        'board': {'id': 'high-scores', 'name': 'High scores'},
      }).board,
      'high-scores',
      reason: 'a board sent whole',
    );
    expect(FriendsBoard.fromJson(scores, board: 'asked').board, 'asked');
  });

  test('lists come 50 a page by ID: go on while next is not null', () async {
    await signInAs('Ana');
    final f = friends();
    for (var i = 4; i >= 0; i--) {
      await f.follow(stranger(i));
      await f.block(stranger(10 + i));
      await f.request(stranger(20 + i));
    }
    server.social.page = 2;
    final first = await f.following();
    expect(first.players.map((p) => p.player), [stranger(0), stranger(1)]);
    expect(first.next, stranger(1));
    final second = await f.following(after: first.next);
    expect(calls().last, 'GET social/follows?after=${stranger(1)}');
    expect(second.players.map((p) => p.player), [stranger(2), stranger(3)]);
    final last = await f.following(after: second.next);
    expect(last.players.map((p) => p.player), [stranger(4)]);
    expect(last.next, isNull);

    final blocked = await f.blocks(after: stranger(11));
    expect(calls().last, 'GET social/blocks?after=${stranger(11)}');
    expect(blocked.players.map((p) => p.player), [stranger(12), stranger(13)]);
    final sent = await f.requests(incoming: false, after: stranger(23));
    expect(calls().last, 'GET social/requests?box=out&after=${stranger(23)}');
    expect(sent.players.map((p) => p.player), [stranger(24)]);
    expect(sent.next, isNull);

    await expectLater(f.following(after: 'nope'), refused(400));
  });

  test('friend requests: sent, taken back, declined, accepted, and '
      'unfriending ends both sides', () async {
    final ana = await signInAs('Ana');
    final cara = await signInAs('Cara');
    final bram = await signInAs('Bram');
    final f = friends();

    expect(await f.request(ana), isFalse, reason: 'it waits');
    expect(calls().last, 'PUT social/requests/$ana');
    expect(await f.request(ana), isFalse, reason: 'again changes nothing');
    final sent = await f.requests(incoming: false);
    expect(calls().last, 'GET social/requests?box=out');
    expect(sent.players.single.player, ana);
    expect((await f.player(ana)).request, FriendRequestDirection.outgoing);
    await f.cancelRequest(ana);
    expect(calls().last, 'DELETE social/requests/$ana');
    expect((await f.requests(incoming: false)).players, isEmpty);
    await f.cancelRequest(ana);

    await f.request(ana);
    await signInAs('Ana');
    final received = await f.requests();
    expect(calls().last, 'GET social/requests?box=in');
    expect(received.players.single.player, bram);
    expect(received.players.single.name, 'Bram');
    expect((await f.player(bram)).request, FriendRequestDirection.incoming);
    await f.decline(bram);
    expect(calls().last, 'POST social/requests/$bram/decline');
    expect((await f.requests()).players, isEmpty);
    await f.decline(bram);
    await expectLater(f.accept(bram), refused(404));

    await signInAs('Bram');
    expect((await f.requests(incoming: false)).players, isEmpty);
    await f.request(ana);
    await signInAs('Ana');
    await f.accept(bram);
    expect(calls().last, 'POST social/requests/$bram/accept');
    expect((await f.friends()).players.single.player, bram);
    expect(calls().last, 'GET social/friends');
    expect((await f.requests()).players, isEmpty);
    final friend = await f.player(bram);
    expect(
      (friend.friend, friend.request, friend.friendCount),
      (true, null, 1),
    );
    await expectLater(f.accept(cara), refused(404));

    await signInAs('Bram');
    expect((await f.friends()).players.single.player, ana);
    await f.unfriend(ana);
    expect(calls().last, 'DELETE social/friends/$ana');
    expect((await f.friends()).players, isEmpty);
    await f.unfriend(ana);
    await signInAs('Ana');
    expect((await f.friends()).players, isEmpty, reason: 'both sides');
  });

  test('asking a player who asked first makes friends at once', () async {
    final ana = await signInAs('Ana');
    final bram = await signInAs('Bram');
    final f = friends();
    expect(await f.request(ana), isFalse);
    await signInAs('Ana');
    expect(await f.request(bram), isTrue);
    expect((await f.friends()).players.single.player, bram);
    expect((await f.requests()).players, isEmpty);
    expect((await f.requests(incoming: false)).players, isEmpty);
    expect(await f.request(bram), isTrue, reason: 'already friends');
    await signInAs('Bram');
    expect((await f.friends()).players.single.player, ana);
    expect((await f.counts()).requestsOut, 0);
  });

  test('blocking removes follows, friendship and requests both ways, and '
      'stops new ones; unblocking brings none back', () async {
    final ana = await signInAs('Ana');
    final cara = await signInAs('Cara');
    final dan = await signInAs('Dan');
    final bram = await signInAs('Bram');
    final f = friends();
    await f.follow(ana);
    await f.request(ana);
    await signInAs('Cara');
    await f.request(ana);
    await signInAs('Ana');
    await f.follow(bram);
    await f.accept(bram);
    await f.request(dan);
    expect(((await f.counts()).following, (await f.counts()).friends), (1, 1));

    expect(f.blockedIds, isEmpty);
    await f.block(bram);
    expect(calls().last, 'PUT social/blocks/$bram');
    expect(f.blockedIds, {bram});
    expect(f.isBlocked(bram), isTrue);
    await f.block(cara);
    await f.block(dan);
    expect(f.blockedIds, {bram, cara, dan});
    final mine = await f.counts();
    expect(
      (
        mine.following,
        mine.followers,
        mine.friends,
        mine.requestsIn,
        mine.requestsOut,
        mine.blocks,
      ),
      (0, 0, 0, 0, 0, 3),
    );
    expect((await f.player(bram)).blocked, isTrue);
    await expectLater(f.follow(bram), refused(403, 'blocked'));
    await expectLater(f.request(bram), refused(403, 'blocked'));
    expect(
      (await f.blocks()).players.map((p) => p.player),
      unorderedEquals([bram, cara, dan]),
    );

    await signInAs('Bram');
    final his = await f.counts();
    expect(
      (his.following, his.followers, his.friends, his.blocks),
      (0, 0, 0, 0),
    );
    expect(f.blockedIds, isEmpty, reason: "Ana's, not Bram's");
    expect((await f.player(ana)).blocked, isFalse, reason: 'Ana blocks him');
    await expectLater(f.follow(ana), refused(403, 'blocked'));
    await expectLater(f.request(ana), refused(403, 'blocked'));
    await signInAs('Cara');
    expect((await f.requests(incoming: false)).players, isEmpty);
    await signInAs('Dan');
    expect((await f.requests()).players, isEmpty);

    await signInAs('Ana');
    await f.block(bram);
    await f.unblock(bram);
    expect(calls().last, 'DELETE social/blocks/$bram');
    expect(f.blockedIds, {cara, dan});
    expect(f.isBlocked(bram), isFalse);
    await f.unblock(bram);
    expect((await f.friends()).players, isEmpty);
    expect((await f.following()).players, isEmpty);
    expect(await f.follow(bram), isTrue);
  });

  test('loadBlocks reads every page into blockedIds, for the player they '
      'are for', () async {
    await signInAs('Ana');
    final first = friends();
    for (var i = 0; i < 5; i++) {
      await first.block(stranger(i));
    }
    server.social.page = 2;
    final f = friends();
    expect(f.blockedIds, isEmpty, reason: 'not loaded yet');
    expect(f.isBlocked(stranger(0)), isFalse);
    final before = calls().length;
    final loaded = await f.loadBlocks();
    expect(calls().skip(before), [
      'GET social/blocks',
      'GET social/blocks?after=${stranger(1)}',
      'GET social/blocks?after=${stranger(3)}',
    ]);
    expect(loaded, {for (var i = 0; i < 5; i++) stranger(i)});
    expect(f.blockedIds, loaded);
    expect(f.isBlocked(stranger(4)), isTrue);
    expect(() => f.blockedIds.add('x'), throwsUnsupportedError);

    await f.unblock(stranger(0));
    await f.block(stranger(7));
    expect(f.isBlocked(stranger(0)), isFalse);
    expect(f.isBlocked(stranger(7)), isTrue);

    await signInAs('Bram');
    expect(f.blockedIds, isEmpty, reason: "they were Ana's");
    expect(await f.loadBlocks(), isEmpty);
    await signInAs('Ana');
    expect(f.blockedIds, isEmpty, reason: 'loaded for Bram since');
    expect(await f.loadBlocks(), hasLength(5));
  });

  test('a block or unblock made while the blocks load holds', () async {
    await signInAs('Ana');
    final f = friends();
    for (var i = 0; i < 3; i++) {
      await f.block(stranger(i));
    }
    server.social.page = 2;
    final paused = Completer<void>();
    final gate = Completer<void>();
    final client = MockClient((req) async {
      if (req.url.queryParameters.containsKey('after') && !gate.isCompleted) {
        if (!paused.isCompleted) paused.complete();
        await gate.future;
      }
      final copy = http.Request(req.method, req.url)
        ..headers.addAll(req.headers)
        ..bodyBytes = req.bodyBytes;
      return http.Response.fromStream(await server.client.send(copy));
    });
    final g = JustCloudFriends.using(api(client: client));
    final loading = g.loadBlocks();
    await paused.future; // stranger(0) and stranger(1) read
    await g.unblock(stranger(0));
    await g.block(stranger(5));
    gate.complete();
    expect(await loading, {stranger(1), stranger(2), stranger(5)});
    expect(g.isBlocked(stranger(0)), isFalse);
  });

  test('the Following feed: live community games by followed creators, '
      'newest first, a page at a time', () async {
    final ana = await signInAs('Ana');
    final games = [
      for (final title in ['One', 'Two', 'Three']) await publishGame(title),
    ];
    await signInAs('Cara');
    await publishGame('Not followed');
    await signInAs('Bram');
    final f = friends();
    expect((await f.feed()).games, isEmpty);
    await f.follow(ana);

    final page = await f.feed();
    expect(calls().last, 'GET social/feed');
    expect(page.games.map((g) => g.title), ['Three', 'Two', 'One']);
    expect(page.games.first.creator, ana);
    expect(page.games.first.creatorName, isNotEmpty);
    expect(page.next, isNull);

    server.community.games[games[1].id]!['state'] = 'hidden';
    expect((await f.feed()).games.map((g) => g.title), ['Three', 'One']);

    server.community.page = 1;
    final first = await f.feed();
    expect(first.games.single.title, 'Three');
    expect(first.next, games[2].id);
    final second = await f.feed(cursor: first.next);
    expect(calls().last, 'GET social/feed?cursor=${games[2].id}');
    expect(second.games.single.title, 'One');
    expect(second.next, isNull);

    server.community.on = false;
    await expectLater(f.feed(), refused(403, 'service-off'));
  });

  test('a friends board: the player and their friends, best first, ranked '
      'among them', () async {
    final ana = await signInAs('Ana');
    final cara = await signInAs('Cara');
    final bram = await signInAs('Bram');
    server.board('high-scores');
    server.scores['high-scores'] = {ana: 50, bram: 80, cara: 99};
    final f = friends();
    await f.request(ana);
    await signInAs('Ana');
    await f.accept(bram);

    final board = await f.friendsBoard('high-scores');
    expect(calls().last, 'GET boards/high-scores/friends?period=current');
    expect(
      (board.board, board.period, board.friends),
      ('high-scores', '2026-12-11', 1),
    );
    expect(board.scores.map((r) => (r.rank, r.player, r.name, r.score)), [
      (1, bram, 'Bram', 80),
      (2, ana, 'Ana', 50),
    ]);
    expect(board.scores.first.at, DateTime.utc(2026, 12, 11, 10));

    final previous = await f.friendsBoard('high-scores', period: 'previous');
    expect(calls().last, 'GET boards/high-scores/friends?period=previous');
    expect(previous.period, '2026-12-10');

    await signInAs('Cara');
    final alone = await f.friendsBoard('high-scores');
    expect((alone.friends, alone.scores.single.player), (0, cara));

    await expectLater(f.friendsBoard('nope'), refused(404));
  });

  test("the server's refusals come with their codes", () async {
    final ana = await signInAs('Ana');
    final cara = await signInAs('Cara');
    final dan = await signInAs('Dan');
    final bram = await signInAs('Bram');
    final f = friends();

    // The player's own relation reads; changes to it are refused.
    expect((await f.player(bram)).player, bram);
    for (final call in <Future<Object?> Function()>[
      () => f.follow(bram),
      () => f.request(bram),
      () => f.accept(bram),
      () => f.block(bram),
    ]) {
      await expectLater(call(), refused(400, 'self'));
    }

    await expectLater(f.follow('nope'), refused(404, 'no-player'));
    await expectLater(f.player('a/b c'), refused(404, 'no-player'));
    expect(calls().last, 'GET social/players/a%2Fb%20c');
    final before = calls().length;
    await expectLater(f.follow(''), refused(404, 'no-player'));
    await expectLater(f.block(''), refused(404, 'no-player'));
    expect(calls(), hasLength(before), reason: 'checked first');

    server.social.maxFollows = 1;
    await f.follow(ana);
    await expectLater(f.follow(cara), refused(409, 'follow-limit'));
    expect(await f.follow(ana), isTrue, reason: 'again is no new follow');

    server.social.maxRequestsOut = 1;
    await f.request(ana);
    await expectLater(f.request(cara), refused(409, 'request-limit'));
    await f.cancelRequest(ana);

    server.social.maxRequestsIn = 1;
    await signInAs('Dan');
    await f.request(cara);
    await signInAs('Bram');
    await expectLater(f.request(cara), refused(409, 'requests-full'));
    server.social
      ..maxRequestsOut = 50
      ..maxRequestsIn = 500;

    server.social.maxFriends = 1;
    await f.request(ana);
    await signInAs('Ana');
    await f.accept(bram);
    await f.request(dan);
    await signInAs('Dan');
    await f.request(bram);
    await signInAs('Bram');
    await expectLater(f.accept(dan), refused(409, 'friend-limit'));
    await signInAs('Dan');
    await expectLater(f.accept(ana), refused(409, 'friends-full'));

    server.social.maxBlocks = 1;
    await f.block(stranger(1));
    await expectLater(f.block(stranger(2)), refused(409, 'block-limit'));
    await f.block(stranger(1));

    server.social.limited = true;
    await expectLater(f.follow(cara), refused(429, 'too-many-requests'));
    await expectLater(
      f.unblock(stranger(1)),
      refused(429, 'too-many-requests'),
    );
    expect((await f.counts()).blocks, 1, reason: 'reads go on');
    expect(f.blockedIds, {stranger(1)}, reason: 'a refused unblock');
    server.social.limited = false;

    server.social.deleted.add(cara);
    await expectLater(f.follow(cara), refused(404, 'no-player'));
    await expectLater(f.request(cara), refused(404, 'no-player'));
    server.social.deleted.add(dan);
    await expectLater(f.counts(), refused(401, 'player-deleted'));
  });

  test("guests don't use friends: no token is renewed for them", () async {
    final ana = await signInAs('Ana');
    await auth.signOut();
    await auth.signIn();
    final f = friends();
    expect(f.canUse, isFalse);
    await expectLater(f.follow(ana), refused(403, 'account-required'));
    await expectLater(f.counts(), refused(403, 'account-required'));
    await expectLater(f.friends(), refused(403, 'account-required'));
    expect(players.calls.where((c) => c == 'POST session'), isEmpty);
  });

  test('a token from before friends is renewed once, then taken', () async {
    players.issuesAmr = false;
    await auth.signUpWithUsername('Ana', 'password one');
    players.issuesAmr = true;
    expect(await friends().follow(stranger(1)), isTrue);
    expect(calls(), [
      'PUT social/follows/${stranger(1)}',
      'PUT social/follows/${stranger(1)}',
    ]);
    expect(players.calls.where((c) => c == 'POST session'), hasLength(1));
  });

  test('from a server whose link sends no token, account-required renews '
      'once', () async {
    players.linkAnswersToken = false;
    await auth.signIn();
    await auth.linkUsername('Ana', 'password one');
    await friends().block(stranger(1));
    expect(calls(), [
      'PUT social/blocks/${stranger(1)}',
      'PUT social/blocks/${stranger(1)}',
    ]);
    expect(players.calls.where((c) => c == 'POST session'), hasLength(1));
  });
}
