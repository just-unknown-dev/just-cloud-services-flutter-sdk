import 'package:flutter_test/flutter_test.dart';
import 'package:just_cloud_services_flutter_sdk/just_cloud_services_flutter_sdk.dart';

import 'fake_data.dart';
import 'fake_players.dart';

void main() {
  late FakePlayers players;
  late FakeData server;
  late JustCloudAuthProvider auth;

  DataApi api() => DataApi(
    auth,
    apiUrl: 'https://data.example',
    client: server.client,
    wait: (_) async {},
  );

  JustCloudComments comments() => JustCloudComments.using(api());

  /// The data API's comment calls.
  List<String> calls() => [
    for (final c in server.calls)
      if (c.split(' ')[1].startsWith('comments')) c,
  ];

  /// A [DataException] with [status] and [code].
  Matcher refused(int status, [String? code]) => throwsA(
    isA<DataException>()
        .having((e) => e.status, 'status', status)
        .having((e) => e.code, 'code', code),
  );

  /// A line break, typed as its code so no escape is needed.
  final lineBreak = String.fromCharCode(0x0A);

  /// Signs out, then in as a new player [name].
  Future<String> switchTo(String name) async {
    await auth.signOut();
    await auth.signUpWithUsername(name, 'password $name');
    return auth.player.value!.id;
  }

  Future<CommunityGame> publishGame() =>
      JustCloudCommunity.using(api()).publish(
        title: 'Canyon run',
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
  });

  test('a signed-up player writes and reads a thread, and replies under a '
      'comment', () async {
    await auth.signUpWithUsername('Ana', 'password one');
    final c = comments();
    final first = await c.write('moss_run', '  First!  ');
    expect(calls(), ['POST comments/moss_run']);
    expect(server.comments.bodies.last, {'text': 'First!'}, reason: 'trimmed');
    expect(first.text, 'First!');
    expect(first.by, auth.player.value!.id);
    expect(first.name, startsWith('Player '));
    expect(first.at, DateTime.utc(2026, 12, 19, 10));
    expect(
      (first.likes, first.replies, first.liked, first.mine),
      (0, 0, false, true),
    );
    expect((first.hidden, first.isReply, first.parent), (false, false, null));

    final reply = await c.reply('moss_run', first.id, 'Me too.');
    expect(calls().last, 'POST comments/moss_run/${first.id}/replies');
    expect(server.comments.bodies.last, {'text': 'Me too.'});
    expect(reply.isReply, isTrue);
    expect(reply.parent, first.id);
    expect(reply.id, startsWith('${first.id}.'));
    expect(reply.replies, isNull);

    final page = await c.list('moss_run');
    expect(calls().last, 'GET comments/moss_run?sort=new');
    expect(page.thread, 'moss_run');
    expect(page.total, 2, reason: 'comments and replies');
    expect(page.comments.single.id, first.id);
    expect(page.comments.single.replies, 1);
    expect(page.next, isNull);

    final replies = await c.replies('moss_run', first.id);
    expect(calls().last, 'GET comments/moss_run/${first.id}/replies');
    expect((replies.thread, replies.total), (null, null));
    expect(replies.comments.single.id, reply.id);
    expect(replies.comments.single.text, 'Me too.');
    expect(replies.next, isNull);
  });

  test('comments and replies as the data API sends them', () {
    final comment = GameComment.fromJson({
      'id': '0000000000abcdef',
      'by': 'p1',
      'name': 'Ana',
      'text': 'Hello.',
      'at': '2026-12-19T10:00:00.000Z',
      'likes': 3,
      'replies': 2,
      'liked': true,
      'mine': false,
    });
    expect(
      (comment.id, comment.by, comment.name, comment.text),
      ('0000000000abcdef', 'p1', 'Ana', 'Hello.'),
    );
    expect(comment.at, DateTime.utc(2026, 12, 19, 10));
    expect(
      (comment.likes, comment.replies, comment.liked, comment.mine),
      (3, 2, true, false),
    );
    expect(
      (comment.parent, comment.isReply, comment.hidden),
      (null, false, false),
    );

    final reply = GameComment.fromJson({
      'id': '0000000000abcdef.0000000000abcdeg',
      'parent': '0000000000abcdef',
      'by': 'p2',
      'name': 'Bram',
      'text': 'Mine, hidden.',
      'at': '2026-12-19T10:01:00.000Z',
      'likes': 0,
      'liked': false,
      'mine': true,
      'state': 'hidden',
    });
    expect(
      (reply.parent, reply.isReply, reply.replies),
      ('0000000000abcdef', true, null),
    );
    expect((reply.mine, reply.hidden), (true, true));
    expect(
      GameComment.fromJson({'id': '0000000000abcdef.0000000000abcdeg'}).parent,
      '0000000000abcdef',
      reason: 'the ID says whose reply it is',
    );
  });

  test("guests read and report comments but don't write or like: no token "
      'is renewed for them', () async {
    await auth.signUpWithUsername('Ana', 'password one');
    final written = await comments().write('moss_run', 'Hello.');
    await auth.signOut();
    await auth.signIn();
    final c = comments();
    expect((await c.list('moss_run')).comments.single.mine, isFalse);
    await expectLater(
      c.write('moss_run', 'Hi.'),
      refused(403, 'account-required'),
    );
    await expectLater(
      c.reply('moss_run', written.id, 'Hi.'),
      refused(403, 'account-required'),
    );
    await expectLater(
      c.like('moss_run', written.id),
      refused(403, 'account-required'),
    );
    await c.report('moss_run', written.id, CommentReportReason.spam);
    expect(calls().last, 'POST comments/moss_run/${written.id}/reports');
    expect(server.comments.bodies.last, {'reason': 'spam'});
    await c.report(
      'moss_run',
      written.id,
      CommentReportReason.harassment,
      note: ' Name-calling ',
    );
    expect(server.comments.bodies.last, {
      'reason': 'harassment',
      'note': 'Name-calling',
    });
    expect(server.comments.reports.single.$4, 'spam', reason: 'once each');
    expect(players.calls.where((c) => c == 'POST session'), isEmpty);
  });

  test('a token from before comments is renewed once, then taken', () async {
    players.issuesAmr = false;
    await auth.signUpWithUsername('Ana', 'password one');
    players.issuesAmr = true;
    expect((await comments().write('moss_run', 'Hello.')).text, 'Hello.');
    expect(calls(), ['POST comments/moss_run', 'POST comments/moss_run']);
    expect(players.calls.where((c) => c == 'POST session'), hasLength(1));
  });

  test('from a server whose link sends no token, account-required renews '
      'once', () async {
    players.linkAnswersToken = false;
    await auth.signIn();
    await auth.linkUsername('Ana', 'password one');
    await comments().write('moss_run', 'Hello.');
    expect(calls(), ['POST comments/moss_run', 'POST comments/moss_run']);
    expect(players.calls.where((c) => c == 'POST session'), hasLength(1));
  });

  test(
    'pages: newest first, most liked first, and replies oldest first',
    () async {
      await auth.signUpWithUsername('Ana', 'password one');
      final c = comments();
      final made = [
        for (var i = 0; i < 5; i++) await c.write('moss_run', 'C$i'),
      ];
      server.comments.page = 2;
      final first = await c.list('moss_run');
      expect(first.comments.map((c) => c.text), ['C4', 'C3']);
      final second = await c.list('moss_run', after: first.next);
      expect(
        calls().last,
        'GET comments/moss_run?sort=new&after=${first.next}',
      );
      expect(second.comments.map((c) => c.text), ['C2', 'C1']);
      final last = await c.list('moss_run', after: second.next);
      expect(last.comments.map((c) => c.text), ['C0']);
      expect(last.next, isNull);

      await switchTo('Bram');
      await c.like('moss_run', made[3].id);
      await c.like('moss_run', made[1].id);
      final top = await c.list('moss_run', sort: CommentSort.top);
      expect(calls().last, 'GET comments/moss_run?sort=top');
      expect(top.comments.map((c) => c.text), [
        'C1',
        'C3',
      ], reason: 'the older');
      expect(top.comments.every((c) => c.liked && c.likes == 1), isTrue);
      // A most-liked page's cursor has a "#", which the query encodes.
      expect(top.next, contains('#'));
      final more = await c.list(
        'moss_run',
        sort: CommentSort.top,
        after: top.next,
      );
      expect(
        calls().last,
        'GET comments/moss_run?sort=top&after=${Uri.encodeQueryComponent(top.next!)}',
      );
      expect(more.comments.map((c) => c.text), ['C0', 'C2']);

      final parent = made.first;
      for (var i = 0; i < 3; i++) {
        await c.reply('moss_run', parent.id, 'R$i');
      }
      final replies = await c.replies('moss_run', parent.id);
      expect(replies.comments.map((c) => c.text), ['R0', 'R1']);
      final rest = await c.replies('moss_run', parent.id, after: replies.next);
      expect(
        calls().last,
        'GET comments/moss_run/${parent.id}/replies?after=${replies.next}',
      );
      expect(rest.comments.map((c) => c.text), ['R2']);
      expect(rest.next, isNull);
    },
  );

  test('a hidden comment: its writer sees it, marked; nobody else does, and '
      'nobody replies to it', () async {
    await auth.signUpWithUsername('Ana', 'password one');
    final c = comments();
    final written = await c.write('moss_run', 'Hello.');
    server.comments.hide('moss_run', written.id);
    final mine = (await c.list('moss_run')).comments.single;
    expect((mine.id, mine.hidden, mine.mine), (written.id, true, true));
    await expectLater(
      c.reply('moss_run', written.id, 'More.'),
      refused(409, 'comment-hidden'),
    );
    await switchTo('Bram');
    expect((await c.list('moss_run')).comments, isEmpty);
    await expectLater(c.replies('moss_run', written.id), refused(404));
  });

  test("deleting: a writer's own goes, a comment with its replies; a "
      "community game's creator removes others'", () async {
    await auth.signUpWithUsername('Ana', 'password one');
    final c = comments();
    final game = await publishGame();
    final thread = JustCloudComments.communityThread(game.id);
    expect(thread, 'u-${game.id}');
    final own = await c.write(thread, 'Play my game.');

    await switchTo('Bram');
    final kept = await c.write(thread, 'Nice one.');
    final rude = await c.write(thread, 'Rude words.');
    final first = await c.reply(thread, own.id, 'Agreed.');
    await c.reply(thread, own.id, 'Agreed again.');
    await expectLater(c.delete(thread, own.id), refused(403));
    expect(await c.delete(thread, first.id), CommentDeletion.deleted);
    expect(calls().last, 'DELETE comments/$thread/${first.id}');
    final page = await c.list(thread);
    expect(page.comments.firstWhere((c) => c.id == own.id).replies, 1);

    await auth.signOut();
    await auth.signInWithUsername('Ana', 'password one');
    expect(await c.delete(thread, rude.id), CommentDeletion.removed);
    expect(calls().last, 'DELETE comments/$thread/${rude.id}');
    expect((await c.list(thread)).comments.map((c) => c.id), [kept.id, own.id]);
    expect(await c.delete(thread, own.id), CommentDeletion.deleted);
    expect(
      server.comments.threads[thread]!.keys.where((k) => k.startsWith(own.id)),
      isEmpty,
      reason: 'its replies went with it',
    );

    await auth.signOut();
    await auth.signInWithUsername('Bram', 'password Bram');
    final left = (await c.list(thread)).comments;
    expect(left.map((c) => (c.id, c.hidden)), [
      (rude.id, true),
      (kept.id, false),
    ]);
  });

  test('likes: once a player, taken back, and not their own', () async {
    await auth.signUpWithUsername('Ana', 'password one');
    final c = comments();
    final written = await c.write('moss_run', 'Hello.');
    final reply = await c.reply('moss_run', written.id, 'Anyone?');
    await expectLater(c.like('moss_run', written.id), refused(400));

    await switchTo('Bram');
    final liked = await c.like('moss_run', written.id);
    expect(calls().last, 'PUT comments/moss_run/${written.id}/like');
    expect((liked.liked, liked.likes), (true, 1));
    final again = await c.like('moss_run', written.id);
    expect((again.liked, again.likes), (true, 1));
    final seen = (await c.list('moss_run')).comments.single;
    expect((seen.liked, seen.likes), (true, 1));
    expect((await c.like('moss_run', reply.id)).likes, 1);
    expect(calls().last, 'PUT comments/moss_run/${reply.id}/like');

    final unliked = await c.unlike('moss_run', written.id);
    expect(calls().last, 'DELETE comments/moss_run/${written.id}/like');
    expect((unliked.liked, unliked.likes), (false, 0));
    final none = await c.unlike('moss_run', written.id);
    expect((none.liked, none.likes), (false, 0));
  });

  test('counts: many threads at once, each once, 0 for none', () async {
    await auth.signUpWithUsername('Ana', 'password one');
    final c = comments();
    final written = await c.write('moss_run', 'Hello.');
    await c.reply('moss_run', written.id, 'Again.');
    await c.write('canyon', 'Hi.');
    final counts = await c.counts(['moss_run', 'canyon', 'quiet', 'moss_run']);
    expect(counts, {'moss_run': 2, 'canyon': 1, 'quiet': 0});
    expect(calls().last, startsWith('GET comments?'));
    expect(Uri.splitQueryString(calls().last.split('?').last), {
      'threads': 'moss_run,canyon,quiet',
    });

    final before = calls().length;
    await expectLater(c.counts(const []), refused(400));
    await expectLater(
      c.counts([for (var i = 0; i < 51; i++) 't$i']),
      refused(400),
    );
    await expectLater(c.counts(['moss_run', 'Moss']), refused(400));
    expect(calls(), hasLength(before), reason: 'checked first');
    expect(
      await c.counts([for (var i = 0; i < 50; i++) 't$i']),
      hasLength(JustCloudComments.maxCountThreads),
    );
  });

  test('threads, IDs, text and notes are checked before calling', () async {
    await auth.signUpWithUsername('Ana', 'password one');
    final c = comments();
    final written = await c.write('moss_run', 'Hello.');
    final reply = await c.reply('moss_run', written.id, 'Again.');
    final before = calls().length;

    for (final thread in [
      '',
      'Moss',
      '-moss',
      'moss run',
      'moss/run',
      'x' * 49,
      'u-moss',
      'u-${'a' * 15}',
      'u-${'A' * 16}',
    ]) {
      await expectLater(c.list(thread), refused(400), reason: thread);
      await expectLater(c.write(thread, 'Hi.'), refused(400), reason: thread);
    }
    await expectLater(c.like('Moss', written.id), refused(400));

    for (final id in [
      'nope',
      'ABCDEFGHIJKLMNOP',
      '${written.id}.',
      '${reply.id}.${written.id}',
    ]) {
      await expectLater(c.like('moss_run', id), refused(404), reason: id);
      await expectLater(c.unlike('moss_run', id), refused(404), reason: id);
      await expectLater(c.delete('moss_run', id), refused(404), reason: id);
      await expectLater(
        c.report('moss_run', id, CommentReportReason.other),
        refused(404),
        reason: id,
      );
    }
    // Replies are under comments, not under replies.
    await expectLater(c.replies('moss_run', reply.id), refused(404));
    await expectLater(c.reply('moss_run', reply.id, 'Deeper.'), refused(404));

    // Line breaks are fine, up to 10 lines; control and hidden characters
    // aren't: a tab, a carriage return, a zero-width space, a soft hyphen,
    // a Hangul filler, a line separator, a right-to-left override.
    for (final text in [
      '   ',
      'x' * 501,
      List.filled(11, 'line').join(lineBreak),
      for (final hidden in [9, 13, 0x200B, 0xAD, 0x3164, 0x2028, 0x202E])
        'Ro${String.fromCharCode(hidden)}ck',
    ]) {
      await expectLater(c.write('moss_run', text), refused(400), reason: text);
      await expectLater(
        c.reply('moss_run', written.id, text),
        refused(400),
        reason: text,
      );
    }
    for (final note in ['x' * 201, 'Hid${String.fromCharCode(0x200B)}den']) {
      await expectLater(
        c.report('moss_run', written.id, CommentReportReason.other, note: note),
        refused(400),
      );
    }
    expect(calls(), hasLength(before));

    // 500 characters, emoji counted as one each, and 10 lines are fine.
    expect((await c.write('moss_run', '🎮' * 500)).text, '🎮' * 500);
    final lines = List.filled(10, 'line').join(lineBreak);
    expect(
      (await c.write('moss_run', ' $lines$lineBreak ')).text,
      lines,
      reason: 'trimmed',
    );
    expect((await c.list('x' * 48)).comments, isEmpty);
  });

  test("the server's refusals come with their codes", () async {
    await auth.signUpWithUsername('Ana', 'password one');
    final c = comments();
    final me = auth.player.value!.id;
    await expectLater(
      c.write('moss_run', 'What the heck'),
      refused(400, 'text-refused'),
    );
    final written = await c.write('moss_run', 'Hello.');

    server.comments.perComment = 1;
    await c.reply('moss_run', written.id, 'One.');
    await expectLater(
      c.reply('moss_run', written.id, 'Two.'),
      refused(409, 'replies-full'),
    );
    server.comments.perThread = 1;
    await expectLater(
      c.write('moss_run', 'Again.'),
      refused(409, 'thread-full'),
    );

    server.comments.limited = true;
    await expectLater(
      c.write('canyon', 'Hi.'),
      refused(429, 'too-many-requests'),
    );
    server.comments.limited = false;

    server.comments.banned.add(me);
    await expectLater(
      c.write('canyon', 'Hi.'),
      refused(403, 'commenting-banned'),
    );
    await switchTo('Bram');
    server.comments.banned.add(auth.player.value!.id);
    await expectLater(
      c.like('moss_run', written.id),
      refused(403, 'commenting-banned'),
    );
    server.comments.banned.clear();

    await auth.signOut();
    await auth.signInWithUsername('Ana', 'password one');
    final game = await publishGame();
    final thread = JustCloudComments.communityThread(game.id);
    server.community.games[game.id]!['state'] = 'hidden';
    await expectLater(c.write(thread, 'Hi.'), refused(409, 'comments-closed'));
    await expectLater(
      c.list(JustCloudComments.communityThread('${'0' * 15}z')),
      refused(404),
      reason: 'no such community game',
    );

    server.comments.deleted.add(me);
    await expectLater(c.write('canyon', 'Hi.'), refused(401, 'player-deleted'));
    server.comments.deleted.clear();

    server.comments.on = false;
    await expectLater(c.list('moss_run'), refused(403, 'service-off'));
    await expectLater(c.counts(['moss_run']), refused(403, 'service-off'));
  });
}
