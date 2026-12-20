import 'dart:collection';
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:just_cloud_services_flutter_sdk/just_cloud_services_flutter_sdk.dart';

import 'fake_data.dart';
import 'fake_players.dart';
import 'fake_storage.dart';

/// A list that says it's [length] long without holding the bytes.
class _Huge extends ListBase<int> {
  _Huge(this.length);

  @override
  int length;

  @override
  int operator [](int index) => 0;

  @override
  void operator []=(int index, int value) {}
}

/// [req], sent on to [to] (a request a MockClient has can't be sent again).
Future<http.Response> _forward(http.Client to, http.Request req) async =>
    http.Response.fromStream(
      await to.send(
        http.Request(req.method, req.url)
          ..headers.addAll(req.headers)
          ..bodyBytes = req.bodyBytes,
      ),
    );

Matcher _refused(int? status, [Object? message]) => throwsA(
  isA<DataException>()
      .having((e) => e.status, 'status', status)
      .having((e) => e.message, 'message', message ?? anything),
);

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

  String me() => auth.player.value!.id;

  group('game files', () {
    late FakeCdn cdn;
    late DateTime clock;
    late JustCloudFiles files;

    setUp(() {
      cdn = FakeCdn();
      clock = DateTime.utc(2026, 12, 15, 10);
      files = JustCloudFiles(
        game: 'dustline',
        client: cdn.client,
        now: () => clock,
      );
    });

    test('the list, from files.json on the game\'s host', () async {
      cdn.put(
        'levels/1.json',
        utf8.encode('{"level":1}'),
        type: 'application/json',
      );
      cdn.put('art/sky.png', [1, 2, 3], type: 'image/png');
      final list = await files.list();
      expect(cdn.calls, ['GET /files.json']);
      expect(list.map((f) => (f.path, f.size, f.type)), [
        ('levels/1.json', 11, 'application/json'),
        ('art/sky.png', 3, 'image/png'),
      ]);
      expect(list.first.etag, 'etag0');
      expect(list.first.updated, DateTime.utc(2026, 12, 15, 10));
      expect(
        files.url('levels/1.json').toString(),
        'https://dustline.play.justunknown.com/files/levels/1.json',
      );
      expect(
        files.baseUrl.toString(),
        'https://dustline.play.justunknown.com/',
      );
    });

    test('downloads are kept in memory by etag', () async {
      cdn.put('levels/1.json', utf8.encode('one'));
      expect(utf8.decode(await files.download('levels/1.json')), 'one');
      expect(utf8.decode(await files.download('levels/1.json')), 'one');
      expect(cdn.calls, ['GET /files.json', 'GET /files/levels/1.json']);

      // Replaced: the next list (over a minute later) has a new etag.
      cdn.put('levels/1.json', utf8.encode('two'));
      clock = clock.add(const Duration(seconds: 30));
      expect(utf8.decode(await files.download('levels/1.json')), 'one');
      clock = clock.add(const Duration(seconds: 31));
      expect(utf8.decode(await files.download('levels/1.json')), 'two');
      expect(cdn.calls.skip(2), [
        'GET /files.json',
        'GET /files/levels/1.json',
      ]);

      final bytes = await files.download('levels/1.json');
      expect(() => bytes[0] = 0, throwsUnsupportedError);
      files.clearCache();
      await files.download('levels/1.json');
      expect(cdn.calls.last, 'GET /files/levels/1.json');
    });

    test('bytes are kept only under the etag they came with', () async {
      // Without one, they aren't kept at all.
      cdn.etagHeader = false;
      cdn.put('a.txt', utf8.encode('one'));
      await files.download('a.txt');
      await files.download('a.txt');
      expect(cdn.calls.where((c) => c == 'GET /files/a.txt'), hasLength(2));
      expect(files.cachedBytes, 0);

      // The list is newer than the copy the host still serves: the old
      // bytes aren't kept under the list's new etag.
      cdn.etagHeader = true;
      await files.download('a.txt'); // kept under its etag
      cdn.stale['a.txt'] = cdn.files['a.txt']!;
      cdn.put('a.txt', utf8.encode('two')); // listed with a new etag
      clock = clock.add(const Duration(minutes: 1));
      expect(utf8.decode(await files.download('a.txt')), 'one');
      cdn.stale.clear();
      expect(utf8.decode(await files.download('a.txt')), 'two');
      expect(utf8.decode(await files.download('a.txt')), 'two');
      expect(cdn.calls.where((c) => c == 'GET /files/a.txt'), hasLength(5));
    });

    test('downloads at once share one request, and are counted once', () async {
      final small = JustCloudFiles(
        game: 'dustline',
        client: cdn.client,
        now: () => clock,
        maxCachedBytes: 5,
      );
      cdn.put('a', [1, 2, 3]);
      cdn.put('b', [4, 5]);
      final got = await Future.wait([
        small.download('a'),
        small.download('a'),
        small.download('b'),
      ]);
      expect(got.map((bytes) => bytes.length), [3, 3, 2]);
      expect(
        cdn.calls,
        unorderedEquals(['GET /files.json', 'GET /files/a', 'GET /files/b']),
      );
      expect(small.cachedBytes, 5);
      cdn.calls.clear();
      await small.download('a');
      await small.download('b');
      expect(cdn.calls, isEmpty, reason: 'both still kept');

      // A changed file's new bytes replace its old ones in the count.
      cdn.put('a', [7, 8, 9]);
      clock = clock.add(const Duration(minutes: 1));
      final again = await Future.wait([
        small.download('a'),
        small.download('a'),
      ]);
      expect(again.first, [7, 8, 9]);
      expect(cdn.calls, ['GET /files.json', 'GET /files/a']);
      expect(small.cachedBytes, 5);
      await small.download('b');
      expect(cdn.calls, hasLength(2), reason: 'b is still kept');
    });

    test('a file is downloaded even when files.json can\'t be read, or '
        'doesn\'t list it yet', () async {
      cdn.put('levels/1.json', utf8.encode('one'));
      cdn.listStatus = 503;
      expect(utf8.decode(await files.download('levels/1.json')), 'one');
      await expectLater(files.list(), _refused(503));

      cdn.listStatus = null;
      await files.list();
      cdn.put('levels/2.json', utf8.encode('two')); // after the list was read
      expect(utf8.decode(await files.download('levels/2.json')), 'two');
      expect(cdn.calls.last, 'GET /files/levels/2.json');
    });

    test('offline, a kept file is given however old the list is; one the '
        'list says has changed is not', () async {
      cdn.put('levels/1.json', utf8.encode('one'));
      cdn.put('levels/2.json', utf8.encode('two'));
      await files.download('levels/1.json');
      await files.download('levels/2.json');

      cdn.offline = true;
      clock = clock.add(const Duration(minutes: 5));
      expect(utf8.decode(await files.download('levels/1.json')), 'one');
      await expectLater(files.list(), _refused(null));

      // The list, read again, says 2 has changed: its kept bytes are old.
      cdn.offline = false;
      cdn.put('levels/2.json', utf8.encode('two, again'));
      await files.list();
      cdn.offline = true;
      await expectLater(files.download('levels/2.json'), _refused(null));
      expect(utf8.decode(await files.download('levels/1.json')), 'one');

      // Not kept: nothing to give.
      await expectLater(files.download('levels/3.json'), _refused(null));
    });

    test('only up to maxCachedBytes are kept, the oldest let go', () async {
      final small = JustCloudFiles(
        game: 'dustline',
        client: cdn.client,
        now: () => clock,
        maxCachedBytes: 5,
      );
      cdn.put('a', [1, 2, 3]);
      cdn.put('b', [4, 5, 6]);
      cdn.put('big', List.filled(6, 0));
      await small.download('a');
      await small.download('b'); // a is let go
      await small.download('big'); // not kept
      cdn.calls.clear();
      await small.download('b');
      await small.download('a');
      await small.download('big');
      expect(cdn.calls, ['GET /files/a', 'GET /files/big']);
    });

    test('no such file, no Storage, bad paths, no connection', () async {
      cdn.put('a.txt', [1]);
      await expectLater(
        files.download('b.txt'),
        _refused(404, 'dustline has no game file "b.txt".'),
      );
      cdn.storageOn = false;
      await expectLater(files.list(), _refused(404, contains('Storage')));

      cdn.calls.clear();
      for (final bad in [
        '',
        '/a',
        'a/',
        'a//b',
        '.env',
        'a/../b',
        'a b',
        'é',
      ]) {
        expect(() => files.url(bad), _refused(400), reason: bad);
        await expectLater(files.download(bad), _refused(400), reason: bad);
      }
      expect(() => files.url('a' * 201), _refused(400));
      expect(files.url('a' * 200).path, '/files/${'a' * 200}');
      expect(cdn.calls, isEmpty, reason: 'refused before calling');

      final down = JustCloudFiles(
        game: 'dustline',
        client: MockClient((_) async => throw http.ClientException('down')),
      );
      await expectLater(
        down.list(),
        _refused(null, contains('Couldn’t reach')),
      );
    });

    test(
      'a version: /files/_v/{etag}/{path}, no list, kept by its etag',
      () async {
        final one = 'a' * 32;
        final two = 'b' * 32;
        cdn.put('levels/1.json', utf8.encode('one'), etag: one);
        expect(
          files.url('levels/1.json', etag: '"$one"').toString(),
          'https://dustline.play.justunknown.com/files/_v/$one/levels/1.json',
        );
        expect(
          utf8.decode(await files.download('levels/1.json', etag: one)),
          'one',
        );
        expect(
          utf8.decode(await files.download('levels/1.json', etag: one)),
          'one',
        );
        expect(cdn.calls, ['GET /files/_v/$one/levels/1.json']);

        // A new version: a new address, downloaded once, and kept instead.
        cdn.put('levels/1.json', utf8.encode('two'), etag: two);
        expect(
          utf8.decode(await files.download('levels/1.json', etag: two)),
          'two',
        );
        expect(
          utf8.decode(await files.download('levels/1.json', etag: two)),
          'two',
        );
        // And the plain download trusts it while the list agrees.
        expect(utf8.decode(await files.download('levels/1.json')), 'two');
        expect(cdn.calls.skip(1), [
          'GET /files/_v/$two/levels/1.json',
          'GET /files.json',
        ]);
      },
    );

    test(
      "a version that isn't served: never kept under its etag; the file as it is now",
      () async {
        final one = '1' * 32;
        final two = '2' * 32;
        cdn.put('a.txt', utf8.encode('two'), etag: two);
        // Asked for an old etag after the file changed: the edge keeps the
        // new bytes under the old address for a day.
        expect(utf8.decode(await files.download('a.txt', etag: one)), 'two');
        expect(cdn.calls, ['GET /files/_v/$one/a.txt', 'GET /files/a.txt']);
        // Kept, but by their own etag.
        cdn.calls.clear();
        expect(utf8.decode(await files.download('a.txt', etag: two)), 'two');
        expect(cdn.calls, isEmpty);

        // Reverted to the old bytes: the edge's copy under that address is
        // still the newer one, so the file's own address is asked.
        cdn.put('a.txt', utf8.encode('one'), etag: one);
        expect(utf8.decode(await files.download('a.txt', etag: one)), 'one');
        expect(cdn.calls, ['GET /files/_v/$one/a.txt', 'GET /files/a.txt']);

        // Gone: 404, from either address.
        cdn.files.remove('a.txt');
        cdn.versions.clear();
        files.clearCache();
        await expectLater(
          files.download('a.txt', etag: one),
          _refused(404, contains('no game file "a.txt"')),
        );

        // Offline: bytes kept under another etag are old, so they aren't given.
        cdn.put('b.txt', utf8.encode('b'), etag: one);
        await files.download('b.txt', etag: one);
        cdn.offline = true;
        expect(utf8.decode(await files.download('b.txt', etag: one)), 'b');
        await expectLater(
          files.download('b.txt', etag: two),
          _refused(null, contains('Couldn’t reach')),
        );
      },
    );

    test("an etag that can't be a file's is refused before calling", () async {
      for (final etag in ['', 'etag0', 'A' * 32, '${'a' * 32}-', 'a' * 31]) {
        expect(
          () => files.url('a.txt', etag: etag),
          _refused(400),
          reason: etag,
        );
        await expectLater(files.download('a.txt', etag: etag), _refused(400));
      }
      expect(
        files.url('a.png', etag: '${'a' * 32}-12').path,
        '/files/_v/${'a' * 32}-12/a.png',
      );
      expect(cdn.calls, isEmpty);
    });
  });

  group('player files', () {
    test('upload: sign, POST the form to the storage, then commit', () async {
      final files = JustCloudPlayerFiles.using(api());
      final bytes = utf8.encode('save one');
      final file = await files.upload('saves/slot1.bin', bytes);
      expect(file.path, 'saves/slot1.bin');
      expect(file.size, 8);
      expect(file.type, 'application/octet-stream');
      expect(server.calls, ['POST uploads', 'PUT files/saves/slot1.bin']);

      // The signed fields in their order, then the file, last.
      final form = server.storage.forms.single;
      expect(form.map((p) => p.$1), [
        'key',
        'Content-Type',
        'X-Amz-Algorithm',
        'Policy',
        'X-Amz-Signature',
        'file',
      ]);
      expect(form.first.$2, 'staging/dustline/${me()}/up0');
      expect(form.last.$2, '<8 bytes>');
      expect(
        server.storage.objects['players/dustline/${me()}/up0']!.bytes,
        bytes,
      );
      expect(
        server.storage.objects.keys.where((k) => k.startsWith('staging')),
        isEmpty,
      );
    });

    test('the sign request\'s body; a type from the extension; Content-Type '
        'added when the fields haven\'t it', () async {
      final bodies = <String, Object?>{};
      final recording = MockClient((req) async {
        if (req.url.path.endsWith('/uploads')) {
          bodies[req.url.path] = jsonDecode(req.body);
        }
        return _forward(server.client, req);
      });
      server.signsType = false;
      final files = JustCloudPlayerFiles.using(api(client: recording));
      final file = await files.upload('shots/1.png', [1, 2, 3]);
      expect(bodies.values.single, {
        'kind': 'file',
        'path': 'shots/1.png',
        'size': 3,
        'type': 'image/png',
      });
      expect(file.type, 'image/png');
      final form = server.storage.forms.single;
      expect(form.map((p) => p.$1).toList().sublist(form.length - 2), [
        'Content-Type',
        'file',
      ]);
      expect(form[form.length - 2].$2, 'image/png');

      await files.upload('data.dat', [1], type: 'application/x-dust');
      expect(
        server.storage.forms.last.firstWhere((p) => p.$1 == 'Content-Type').$2,
        'application/x-dust',
      );
    });

    test(
      'list, usage, download through a signed URL, replace, delete',
      () async {
        final files = JustCloudPlayerFiles.using(api());
        await files.upload('b.txt', utf8.encode('bee'));
        await files.upload('a.txt', utf8.encode('ay'));
        expect((await files.list()).map((f) => (f.path, f.size, f.type)), [
          ('a.txt', 2, 'text/plain'),
          ('b.txt', 3, 'text/plain'),
        ]);
        final usage = await files.usage();
        expect(
          [usage.bytes, usage.quotaBytes, usage.files],
          [5, 10 * 1024 * 1024, 2],
        );
        expect(usage.left, 10 * 1024 * 1024 - 5);

        expect(utf8.decode(await files.download('b.txt')), 'bee');
        expect(server.storage.calls.last, startsWith('GET /players/dustline/'));

        await files.upload('b.txt', utf8.encode('bumble'));
        expect(utf8.decode(await files.download('b.txt')), 'bumble');
        expect((await files.usage()).bytes, 8);
        expect(
          server.storage.objects.keys.where((k) => k.startsWith('players/')),
          hasLength(2),
          reason: 'the replaced object is gone',
        );

        await files.delete('a.txt');
        expect((await files.list()).map((f) => f.path), ['b.txt']);
        await expectLater(files.download('a.txt'), _refused(404));
        await expectLater(files.delete('a.txt'), _refused(404));
        expect(server.calls.last, 'DELETE files/a.txt');
      },
    );

    test(
      'refused before calling: paths, empty and huge files, types',
      () async {
        final files = JustCloudPlayerFiles.using(api());
        for (final bad in [
          '',
          '/a',
          'a/',
          'a//b',
          '.hidden',
          'a/.b',
          'a/../b',
          'a b',
          'a' * 201,
        ]) {
          await expectLater(files.upload(bad, [1]), _refused(400), reason: bad);
          await expectLater(files.download(bad), _refused(400), reason: bad);
          await expectLater(files.delete(bad), _refused(400), reason: bad);
        }
        await expectLater(
          files.upload('a', const []),
          _refused(400, contains('1 byte')),
        );
        await expectLater(
          files.upload('a', _Huge(100 * 1024 * 1024 + 1)),
          _refused(413, contains('100 MB')),
        );
        for (final bad in [
          'png',
          'image/',
          'text/plain; charset=utf-8',
          'a/b c',
        ]) {
          await expectLater(
            files.upload('a', [1], type: bad),
            _refused(400),
            reason: bad,
          );
        }
        expect(server.calls, isEmpty);
        expect(server.storage.calls, isEmpty);
      },
    );

    test('content types as the server keeps them: trimmed, lowercase, up to '
        '64 characters a side', () async {
      final files = JustCloudPlayerFiles.using(api());
      for (final bad in ['${'a' * 65}/b', 'a/${'b' * 65}']) {
        await expectLater(
          files.upload('a', [1], type: bad),
          _refused(400),
          reason: bad,
        );
      }
      expect(server.calls, isEmpty);
      expect(
        (await files.upload('a', [1], type: ' Image/PNG ')).type,
        'image/png',
      );
      expect(
        server.storage.forms.last.firstWhere((p) => p.$1 == 'Content-Type').$2,
        'image/png',
      );
      final longest = '${'a' * 64}/${'b' * 64}';
      expect((await files.upload('b', [1], type: longest)).type, longest);
    });

    test(
      'the upload limit and commit conflicts are passed on, not retried',
      () async {
        const tooMany =
            'Too many uploads from this player: wait an hour and try again.';
        const changed =
            'The upload changed while it was being committed: commit it again.';
        const committed =
            'That upload was committed already: upload the file again.';

        final files = JustCloudPlayerFiles.using(api());
        server.failNextWith.add((429, tooMany));
        await expectLater(files.upload('a', [1]), _refused(429, tooMany));
        expect(server.calls, ['POST uploads']);
        expect(server.storage.calls, isEmpty);
        for (final conflict in [changed, committed]) {
          server.calls.clear();
          server.onCall = (call) {
            if (call.startsWith('PUT ')) {
              server.failNextWith.add((409, conflict));
            }
          };
          await expectLater(files.upload('a', [1]), _refused(409, conflict));
          expect(server.calls, ['POST uploads', 'PUT files/a']);
        }

        final shared = JustCloudSharedFiles.using(api());
        server.onCall = null;
        server.calls.clear();
        server.failNextWith.add((429, tooMany));
        await expectLater(shared.upload('n', [1]), _refused(429, tooMany));
        expect(server.calls, ['POST uploads']);
        server.calls.clear();
        server.onCall = (call) {
          if (call == 'POST shared') server.failNextWith.add((409, committed));
        };
        await expectLater(shared.upload('n', [1]), _refused(409, committed));
        expect(server.calls, ['POST uploads', 'POST shared']);
        expect(waits, isEmpty);
      },
    );

    test('the server\'s and the storage\'s refusals', () async {
      final files = JustCloudPlayerFiles.using(api());
      server.quotaBytes = 4;
      await expectLater(files.upload('a', [1, 2, 3, 4, 5]), _refused(413));

      server.quotaBytes = 100;
      server.storage.failNext.add((403, 'AccessDenied'));
      await expectLater(
        files.upload('a', [1]),
        _refused(403, contains('upload the file again')),
      );
      server.storage.failNext.add((400, 'EntityTooLarge'));
      await expectLater(files.upload('a', [1]), _refused(413));
      expect(
        server.calls.where((c) => c.startsWith('PUT')),
        isEmpty,
        reason: 'nothing committed',
      );

      // A busy storage is tried again.
      server.storage.failNext.addAll([
        (503, 'SlowDown'),
        (500, 'InternalError'),
      ]);
      await files.upload('a', [1]);
      expect(waits, [const Duration(seconds: 1), const Duration(seconds: 2)]);

      server.playerFilesOn = false;
      await expectLater(files.list(), _refused(403));
      server.storageOn = false;
      await expectLater(files.upload('a', [1]), _refused(403));
    });
  });

  group('shared files', () {
    test(
      'upload: sign as shared, POST the form, then commit with the name',
      () async {
        final shared = JustCloudSharedFiles.using(api());
        final file = await shared.upload(
          '  Canyon run  ',
          utf8.encode('{"tiles":[]}'),
          description: ' Fast. ',
        );
        expect(server.calls, ['POST uploads', 'POST shared']);
        expect(file.name, 'Canyon run');
        expect(file.description, 'Fast.');
        expect(file.owner.id, me());
        expect(file.owner.name, startsWith('Player '));
        expect(file.size, 12);
        expect(file.type, 'application/octet-stream');
        expect(file.state, SharedFileState.visible);
        expect(file.reports, 0);
        expect(file.created, DateTime.utc(2026, 12, 15, 10));
        expect(
          server.storage.forms.single.first.$2,
          'staging/dustline/${me()}/up0',
        );
        expect(server.storage.objects.keys, ['shared/dustline/${file.id}']);
      },
    );

    test('the sign and commit bodies', () async {
      final bodies = <Object?>[];
      final recording = MockClient((req) async {
        if (req.url.host == 'data.example') bodies.add(jsonDecode(req.body));
        return _forward(server.client, req);
      });
      final shared = JustCloudSharedFiles.using(api(client: recording));
      await shared.upload('Sky.png', [1, 2]);
      expect(bodies, [
        {'kind': 'shared', 'size': 2, 'type': 'image/png'},
        {'upload': 'up0', 'name': 'Sky.png'},
      ]);
    });

    test('list newest first, mine, pages; download; delete; report', () async {
      final shared = JustCloudSharedFiles.using(api());
      server.sharedPage = 2;
      final first = await shared.upload('One', [1]);
      final second = await shared.upload('Two', [2, 2]);
      final third = await shared.upload('Three', [3, 3, 3]);

      final page = await shared.list();
      expect(page.files.map((f) => f.name), ['Three', 'Two']);
      expect(page.next, second.id);
      final last = await shared.list(cursor: page.next);
      expect(last.files.map((f) => f.name), ['One']);
      expect(last.next, isNull);
      expect(server.calls.last, 'GET shared?cursor=${second.id}');
      await shared.list(mine: true);
      expect(server.calls.last, 'GET shared?mine=true');

      expect(await shared.download(third.id), [3, 3, 3]);
      expect(server.calls.last, 'GET shared/${third.id}');

      await shared.report(first.id, ReportReason.cheating);
      expect(server.reports, {'${first.id}#${me()}'});
      expect(server.calls.last, 'POST shared/${first.id}/reports');

      await shared.delete(first.id);
      expect(server.calls.last, 'DELETE shared/${first.id}');
      await expectLater(shared.download(first.id), _refused(404));
      expect(server.storage.objects, hasLength(2));
    });

    test('another player\'s view: no state or reports; hidden files are '
        'theirs alone; only the owner deletes', () async {
      final mine = JustCloudSharedFiles.using(api());
      final file = await mine.upload('Level', [1]);

      final other = JustCloudAuthProvider(
        game: 'dustline',
        apiUrl: 'https://players.example/',
        sessions: MemorySessionStore(),
        client: players.client,
      );
      await other.signIn();
      final theirs = JustCloudSharedFiles.using(
        DataApi(other, apiUrl: 'https://data.example', client: server.client),
      );
      final seen = (await theirs.list()).files.single;
      expect(seen.owner.id, me());
      expect(seen.state, isNull);
      expect(seen.reports, isNull);
      expect(seen.isHidden, isFalse);
      await expectLater(theirs.delete(file.id), _refused(403));
      await theirs.report(file.id, ReportReason.spam);
      await theirs.report(file.id, ReportReason.spam); // once a player
      expect(server.shared[file.id]!.reports, 1);

      server.shared[file.id]!.state = 'hidden';
      expect((await theirs.list()).files, isEmpty);
      await expectLater(theirs.download(file.id), _refused(404));
      final own = (await mine.list(mine: true)).files.single;
      expect(own.isHidden, isTrue);
      expect(own.reports, 1);
    });

    test(
      'refused before calling: names, descriptions, files, types, IDs',
      () async {
        final shared = JustCloudSharedFiles.using(api());
        await expectLater(shared.upload('', [1]), _refused(400));
        await expectLater(shared.upload('   ', [1]), _refused(400));
        await expectLater(shared.upload('n' * 101, [1]), _refused(400));
        await expectLater(
          shared.upload('n', [1], description: 'd' * 501),
          _refused(400),
        );
        await expectLater(shared.upload('n', const []), _refused(400));
        await expectLater(
          shared.upload('n', _Huge(100 * 1024 * 1024 + 1)),
          _refused(413),
        );
        await expectLater(shared.upload('n', [1], type: 'nope'), _refused(400));
        await expectLater(shared.download(''), _refused(400));
        await expectLater(shared.delete(''), _refused(400));
        await expectLater(shared.report('', ReportReason.other), _refused(400));
        expect(server.calls, isEmpty);

        // The longest name and description are taken.
        await shared.upload('n' * 100, [1], description: 'd' * 500);
      },
    );

    test('names and descriptions as the server takes them', () async {
      final shared = JustCloudSharedFiles.using(api());
      for (final bad in [
        'Two\nlines',
        'Tab\there',
        'Return\rhere',
        'Bell\u0007',
        'Nul\u0000',
        'Del\u007F',
      ]) {
        await expectLater(shared.upload(bad, [1]), _refused(400), reason: bad);
      }
      for (final bad in ['Windows\r\nline', 'Tab\tbed', 'Escape\u001B']) {
        await expectLater(
          shared.upload('n', [1], description: bad),
          _refused(400),
          reason: bad,
        );
      }
      expect(server.calls, isEmpty);

      // Lines break with \n alone; the ends are trimmed, tabs and all.
      final file = await shared.upload('\tLevel one\n', [
        1,
      ], description: ' First\nSecond\t');
      expect(file.name, 'Level one');
      expect(file.description, 'First\nSecond');

      // Lengths count characters (code points), not UTF-16 units.
      await shared.upload('😀' * 100, [1], description: '😀' * 500);
      await expectLater(shared.upload('😀' * 101, [1]), _refused(400));
      await expectLater(
        shared.upload('n', [1], description: '😀' * 501),
        _refused(400),
      );
    });

    test('off: a 403', () async {
      final shared = JustCloudSharedFiles.using(api());
      server.sharedFilesOn = false;
      await expectLater(shared.upload('n', [1]), _refused(403));
      await expectLater(shared.list(), _refused(403));
    });
  });
}
