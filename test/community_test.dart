import 'package:flutter_test/flutter_test.dart';
import 'package:just_cloud_services_flutter_sdk/just_cloud_services_flutter_sdk.dart';

import 'fake_data.dart';
import 'fake_players.dart';

void main() {
  late FakePlayers players;
  late FakeData server;
  late JustCloudAuth auth;

  JustCloudCommunity community() => JustCloudCommunity.using(
    DataApi(
      auth,
      apiUrl: 'https://data.example',
      client: server.client,
      wait: (_) async {},
    ),
  );

  Map<String, Object?> levels(int n) => {
    'format': 1,
    'levels': [
      for (var i = 0; i < n; i++) {'title': 'Level ${i + 1}', 'scene': {}},
    ],
  };

  Future<CommunityGame> publish(
    JustCloudCommunity c, {
    String title = 'Canyon run',
    CommunityBoardOrder? board = CommunityBoardOrder.high,
  }) => c.publish(
    title: title,
    description: '  Three jumps.\nThen a fourth.  ',
    card: {'colour': 'teal'},
    mode: 'runner',
    content: levels(1),
    board: board,
    terms: JustCloudCommunity.terms,
  );

  /// The data API's calls, without the file storage's.
  List<String> calls() => [
    for (final c in server.calls)
      if (c.startsWith('POST community') ||
          c.startsWith('PUT community') ||
          c.startsWith('GET community') ||
          c.startsWith('DELETE community'))
        c,
  ];

  setUp(() async {
    players = FakePlayers();
    server = FakeData(players);
    auth = JustCloudAuth(
      game: 'dustline',
      apiUrl: 'https://players.example/',
      sessions: MemorySessionStore(),
      client: players.client,
    );
  });

  test('guests play and report games but can\'t publish: no token is '
      'renewed for them', () async {
    await auth.signIn();
    final c = community();
    expect(c.canPublish, isFalse);
    await expectLater(
      publish(c),
      throwsA(
        isA<DataException>()
            .having((e) => e.status, 'status', 403)
            .having((e) => e.code, 'code', 'account-required'),
      ),
    );
    expect(calls(), ['POST community']);
    expect(players.calls.where((c) => c == 'POST session'), isEmpty);
  });

  test(
    'a signed-up player publishes; the feed, the game and its levels',
    () async {
      await auth.signUpWithUsername('Ana', 'password one');
      final c = community();
      expect(c.canPublish, isTrue);
      final game = await publish(c);
      expect(game.rev, 1);
      expect(game.title, 'Canyon run');
      expect(
        game.description,
        'Three jumps.\nThen a fourth.',
        reason: 'trimmed',
      );
      expect(game.card, {'colour': 'teal'});
      expect(game.mode, 'runner');
      expect(game.levels, 1);
      expect(game.board!.id, 'u-${game.id}');
      expect(game.board!.order, CommunityBoardOrder.high);
      expect(game.board!.open, isTrue);
      expect(game.state, CommunityGameState.live);
      expect(game.isHidden, isFalse);
      expect((game.reports, game.guestReports), (0, 0), reason: 'its creator');
      expect(game.created, DateTime.utc(2026, 12, 19, 10));

      final page = await c.list();
      expect(page.games.map((g) => g.id), [game.id]);
      expect(page.next, isNull);
      expect((await c.list(mine: true)).games.single.id, game.id);
      expect((await c.list(creator: game.creator)).games.single.id, game.id);
      expect((await c.get(game.id)).title, 'Canyon run');

      final content = await c.content(game.id);
      expect(content.game.rev, 1);
      expect(content.content, levels(1));
      expect(
        server.storage.calls.single,
        'GET /shared/dustline/community/${game.id}/1-abcdef.json',
      );
      // Signed, so neither the player's token nor the API key goes to storage.
      expect(server.storage.headers.single['authorization'], isNull);
    },
  );

  test(
    'another player sees no moderation; a guest reports, once each',
    () async {
      await auth.signUpWithUsername('Ana', 'password one');
      final game = await publish(community());
      await auth.signOut();
      await auth.signIn();
      final c = community();
      final seen = (await c.list()).games.single;
      expect(
        (seen.hiddenBy, seen.reports, seen.guestReports),
        (null, null, null),
      );
      await c.report(game.id, CommunityReportReason.broken, note: ' Level 1 ');
      expect(server.community.reports.single.$3, 'broken');
      expect(server.community.reports.single.$4, 'Level 1');
      await expectLater(
        c.report(game.id, CommunityReportReason.spam, note: 'x' * 201),
        throwsA(isA<DataException>().having((e) => e.status, 'status', 400)),
      );
      expect(server.community.reports, hasLength(1), reason: 'checked first');
    },
  );

  test(
    'a token from before community games is renewed once, then taken',
    () async {
      players.issuesAmr = false;
      await auth.signUpWithUsername('Ana', 'password one');
      players.issuesAmr = true;
      final game = await publish(community());
      expect(game.rev, 1);
      expect(calls(), ['POST community', 'POST community']);
      expect(players.calls.where((c) => c == 'POST session'), hasLength(1));
    },
  );

  test('linking an account answers a token that publishes at once', () async {
    await auth.signIn();
    expect(community().canPublish, isFalse);
    await auth.linkUsername('Ana', 'password one');
    final c = community();
    expect(c.canPublish, isTrue);
    expect(auth.player.value, isNot(isA<LinkedPlayer>()), reason: 'no token');
    await publish(c);
    expect(calls(), ['POST community']);
    expect(players.calls.where((c) => c == 'POST session'), isEmpty);
  });

  test('from a server whose link sends no token, account-required renews '
      'once', () async {
    players.linkAnswersToken = false;
    await auth.signIn();
    await auth.linkUsername('Ana', 'password one');
    await publish(community());
    expect(calls(), ['POST community', 'POST community']);
    expect(players.calls.where((c) => c == 'POST session'), hasLength(1));
  });

  test(
    'updating: from its revision, the board kept, closed and opened again',
    () async {
      await auth.signUpWithUsername('Ana', 'password one');
      final c = community();
      final game = await publish(c);
      Future<CommunityGame> update(
        int rev, {
        CommunityBoardOrder? board,
        bool closeBoard = false,
      }) => c.update(
        game.id,
        rev: rev,
        title: 'Canyon run II',
        content: levels(3),
        board: board,
        closeBoard: closeBoard,
        terms: JustCloudCommunity.terms,
      );

      final kept = await update(1);
      expect((kept.rev, kept.title, kept.levels), (2, 'Canyon run II', 3));
      expect(kept.board!.open, isTrue);
      expect(server.calls.last, 'PUT community/${game.id}');

      await expectLater(
        update(1),
        throwsA(
          isA<DataException>()
              .having((e) => e.status, 'status', 409)
              .having((e) => e.rev, 'rev', 2),
        ),
      );
      final closed = await update(2, closeBoard: true);
      expect(closed.board!.open, isFalse);
      expect(closed.board!.id, 'u-${game.id}', reason: 'its scores stay');
      final open = await update(3, board: CommunityBoardOrder.high);
      expect(open.board!.open, isTrue);
      expect(
        () => update(4, board: CommunityBoardOrder.high, closeBoard: true),
        throwsArgumentError,
      );
      expect((await c.content(game.id)).content, levels(3));
    },
  );

  test('extra boards: published with a game, listed, closed, made and '
      'scored on', () async {
    await auth.signUpWithUsername('Ana', 'password one');
    final c = community();
    final plain = await publish(c);
    expect(plain.boards, isEmpty);
    expect(server.bodies.last.containsKey('boards'), isFalse);

    final game = await c.publish(
      title: 'Canyon run',
      content: levels(2),
      board: CommunityBoardOrder.high,
      boards: {CommunityBoardKind.levels, CommunityBoardKind.fastest},
      terms: JustCloudCommunity.terms,
    );
    expect(server.bodies.last['boards'], ['levels', 'fastest']);
    expect(
      [for (final b in game.boards) (b.id, b.kind, b.order, b.open)],
      [
        (
          'u-${game.id}-levels',
          CommunityBoardKind.levels,
          CommunityBoardOrder.high,
          true,
        ),
        (
          'u-${game.id}-fastest',
          CommunityBoardKind.fastest,
          CommunityBoardOrder.low,
          true,
        ),
      ],
    );
    expect(game.board!.kind, isNull);
    for (final kind in CommunityBoardKind.values) {
      expect(kind.order == CommunityBoardOrder.low, kind.name == 'fastest');
    }
    expect((await c.list()).games.first.boards, hasLength(2));

    Future<CommunityGame> update(int rev, [Set<CommunityBoardKind>? boards]) =>
        c.update(
          game.id,
          rev: rev,
          title: 'Canyon run',
          content: levels(2),
          boards: boards,
          terms: JustCloudCommunity.terms,
        );
    Map<String, bool> open(CommunityGame g) => {
      for (final b in g.boards) b.kind!.name: b.open,
    };
    expect(open(await update(1)), {'levels': true, 'fastest': true});
    expect(server.bodies.last.containsKey('boards'), isFalse);
    expect(open(await update(2, {CommunityBoardKind.survival})), {
      'levels': false,
      'survival': true,
      'fastest': false,
    });
    expect(open(await update(3, {})).values, everyElement(isFalse));
    expect(server.bodies.last['boards'], isEmpty);

    final sent = server.calls.length;
    await expectLater(
      update(4, CommunityBoardKind.values.toSet()),
      throwsA(isA<DataException>().having((e) => e.status, 'status', 400)),
    );
    expect(server.calls.length, sent, reason: 'refused before calling');
  });

  test('a game from a server without extra boards, or with a kind this SDK '
      'doesn’t know', () {
    expect(CommunityGame.fromJson(const {'id': 'g'}).boards, isEmpty);
    final game = CommunityGame.fromJson(const {
      'id': 'g',
      'boards': [
        {'id': 'u-g-combo', 'kind': 'combo', 'order': 'high', 'on': true},
        {'id': 'u-g-levels', 'kind': 'levels', 'order': 'high', 'on': false},
      ],
    });
    expect(game.boards.single.kind, CommunityBoardKind.levels);
    expect(game.boards.single.open, isFalse);
  });

  test('titles, descriptions, cards, modes and content are checked before '
      'calling', () async {
    await auth.signUpWithUsername('Ana', 'password one');
    final c = community();
    Future<void> refused(
      Future<CommunityGame> Function() publishing,
      int status,
    ) => expectLater(
      publishing(),
      throwsA(isA<DataException>().having((e) => e.status, 'status', status)),
    );
    Future<CommunityGame> withContent(Map<String, Object?> content) =>
        c.publish(title: 'Run', content: content, terms: 1);
    await refused(() => publish(c, title: '   '), 400);
    await refused(() => publish(c, title: 'x' * 41), 400);
    await refused(() => publish(c, title: 'Two\nlines'), 400);
    await refused(() => publish(c, title: 'Tab\there'), 400);
    await refused(() => publish(c, title: 'Hidden\u200Bspace'), 400);
    // As the server, since its security review: a soft hyphen, a Hangul
    // filler, a line separator.
    for (final hidden in ['\u00AD', '\u3164', '\u2028']) {
      await refused(() => publish(c, title: 'Ro${hidden}ck'), 400);
    }
    await refused(
      () => c.publish(
        title: 'Run',
        description: 'x' * 301,
        content: levels(1),
        terms: 1,
      ),
      400,
    );
    await refused(
      () => c.publish(
        title: 'Run',
        card: {'art': 'x' * 2048},
        content: levels(1),
        terms: 1,
      ),
      400,
    );
    await refused(
      () =>
          c.publish(title: 'Run', mode: 'Runner', content: levels(1), terms: 1),
      400,
    );
    await refused(() => withContent(levels(0)), 400);
    await refused(() => withContent(levels(11)), 400);
    await refused(() => withContent({'levels': 'one'}), 400);
    await refused(
      () => withContent({
        'levels': [1],
      }),
      400,
    );
    await refused(
      () => withContent({
        'levels': [
          {'art': 'x' * (256 * 1024)},
        ],
      }),
      413,
    );
    expect(calls(), isEmpty);
    // 40 characters, emoji counted as one each, are fine.
    expect((await publish(c, title: '🎮' * 40)).title, '🎮' * 40);
    expect((await withContent(levels(10))).levels, 10);
  });

  test('the server\'s refusals come with their codes', () async {
    await auth.signUpWithUsername('Ana', 'password one');
    final c = community();
    await expectLater(
      c.publish(title: 'Run', content: levels(1), terms: 0),
      throwsA(
        isA<DataException>().having((e) => e.code, 'code', 'terms-required'),
      ),
    );
    await expectLater(
      publish(c, title: 'What the heck'),
      throwsA(
        isA<DataException>().having((e) => e.code, 'code', 'text-refused'),
      ),
    );
    server.community.on = false;
    await expectLater(
      c.list(),
      throwsA(
        isA<DataException>()
            .having((e) => e.status, 'status', 403)
            .having((e) => e.code, 'code', 'service-off'),
      ),
    );
    await expectLater(
      c.get('nope'),
      throwsA(isA<DataException>().having((e) => e.status, 'status', 404)),
    );
  });

  test('the feed in pages, newest first; deleting', () async {
    await auth.signUpWithUsername('Ana', 'password one');
    final c = community();
    final made = [for (var i = 0; i < 5; i++) await publish(c, title: 'G$i')];
    server.community.page = 2;
    final first = await c.list();
    expect(first.games.map((g) => g.title), ['G4', 'G3']);
    final second = await c.list(cursor: first.next);
    expect(second.games.map((g) => g.title), ['G2', 'G1']);
    final last = await c.list(cursor: second.next);
    expect(last.games.map((g) => g.title), ['G0']);
    expect(last.next, isNull);
    expect(server.calls, contains('GET community?cursor=${first.next}'));

    await c.delete(made.first.id);
    expect((await c.list(mine: true)).games, hasLength(4));
    await expectLater(
      c.get(made.first.id),
      throwsA(isA<DataException>().having((e) => e.status, 'status', 404)),
    );
  });

  test('saves: a game\'s own keys and versions, its saved games, and '
      'deleting them all', () async {
    await auth.signUpWithUsername('Ana', 'password one');
    final c = community();
    final game = await publish(c);
    final saves = c.saves(game.id);
    expect(saves.game, game.id);
    expect(await saves.get('level'), isNull);
    expect(await saves.set('level', 2), 1);
    expect(await saves.setMany({'level': 3, 'stars': 7}), {
      'level': 2,
      'stars': 1,
    });
    expect((await saves.get('level'))!.value, 3);
    expect((await saves.getAll()).keys, unorderedEquals(['level', 'stars']));
    await expectLater(
      saves.set('level', 4, ifVersion: 1),
      throwsA(
        isA<DataException>().having((e) => e.status, 'status', 409).having(
          (e) => e.versions,
          'versions',
          {'level': 2},
        ),
      ),
    );
    await saves.delete('stars');
    expect((await saves.getAll()).keys, ['level']);
    expect(server.calls, contains('POST community/${game.id}/data'));
    expect(
      await JustCloudData.using(
        DataApi(auth, apiUrl: 'https://data.example', client: server.client),
      ).getAll(),
      isEmpty,
      reason: "kept apart from the player's own data",
    );

    final saved = await c.savedGames();
    expect(saved.single.id, game.id);
    expect(saved.single.keys, 1);
    expect(await saves.deleteAll(), isTrue);
    expect(await saves.deleteAll(), isFalse);
    expect(await c.savedGames(), isEmpty);
    expect(() => c.saves('Not-an-id'), throwsA(isA<DataException>()));
  });

  test("a game's board scores through the leaderboards, by its ID", () async {
    await auth.signUpWithUsername('Ana', 'password one');
    final game = await publish(community(), board: CommunityBoardOrder.low);
    expect(game.board!.order, CommunityBoardOrder.low);
    server.board(game.board!.id, name: game.title);
    final boards = JustCloudLeaderboards(
      auth,
      apiUrl: 'https://data.example',
      client: server.client,
    );
    expect((await boards.submit(game.board!.id, 4200)).improved, isTrue);
    expect(server.calls.last, 'POST boards/u-${game.id}');
  });
}
