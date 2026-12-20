import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:just_cloud_services_flutter_sdk/just_cloud_services_flutter_sdk.dart';
import 'package:just_cloud_services_flutter_sdk/src/storage.dart';

import 'fake_data.dart';
import 'fake_players.dart';
import 'fake_storage.dart';

Matcher _refused(int? status, [Object? message]) => throwsA(
  isA<DataException>()
      .having((e) => e.status, 'status', status)
      .having((e) => e.message, 'message', message ?? anything),
);

/// An answer that never ends, [chunk] bytes at a time; [sent] counts the
/// chunks it gave.
class _Endless {
  _Endless({this.contentLength});

  static const chunk = 1024;
  final int? contentLength;
  var sent = 0;
  final requests = <String>[];

  late final client = MockClient.streaming((request, body) async {
    requests.add('${request.method} ${request.url}');
    return http.StreamedResponse(_bytes(), 200, contentLength: contentLength);
  });

  Stream<List<int>> _bytes() async* {
    while (true) {
      sent++;
      yield Uint8List(chunk);
      await Future<void>.delayed(Duration.zero);
    }
  }
}

void main() {
  late FakePlayers players;
  late FakeData server;
  late JustCloudAuthProvider auth;

  DataApi api({http.Client? client}) => DataApi(
    auth,
    apiUrl: 'https://data.example',
    client: client ?? server.client,
    wait: (_) async {},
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
    await auth.signIn();
  });

  String me() => auth.player.value!.id;

  group('addresses', () {
    final client = MockClient((_) async => http.Response('{}', 200));

    test('the players API is https, or http to this computer', () {
      for (final address in [
        'http://players.example/',
        'ftp://players.example/',
        'http://localhost.players.example/',
        'https:///v1/',
      ]) {
        expect(
          () => PlayersApi(
            baseUrl: Uri.parse(address),
            game: 'dustline',
            client: client,
          ),
          throwsArgumentError,
          reason: address,
        );
      }
      for (final address in [
        'https://players.example/',
        'http://localhost:8080/',
        'http://127.0.0.1:3000/',
        'http://[::1]:3000/',
        'http://10.0.2.2:3000/',
      ]) {
        expect(
          PlayersApi(
            baseUrl: Uri.parse(address),
            game: 'dustline',
            client: client,
          ).baseUrl.host,
          isNotEmpty,
          reason: address,
        );
      }
    });

    test('no sign-in goes to an http address', () async {
      final calls = <Uri>[];
      final plain = JustCloudAuthProvider(
        game: 'dustline',
        apiUrl: 'http://players.example/',
        sessions: MemorySessionStore(),
        client: MockClient((req) async {
          calls.add(req.url);
          return http.Response('{}', 200);
        }),
      );

      await expectLater(plain.signIn(), throwsStateError);
      expect(calls, isEmpty);
    });

    test('no data call goes to an http address', () async {
      final calls = <Uri>[];
      final data = DataApi(
        auth,
        apiUrl: 'http://data.example/',
        client: MockClient((req) async {
          calls.add(req.url);
          return http.Response('{}', 200);
        }),
      );

      await expectLater(data.call('GET', 'me'), throwsStateError);
      expect(calls, isEmpty);
    });

    test('signed links that aren’t https are refused', () async {
      final calls = <Uri>[];
      final data = api(
        client: MockClient((req) async {
          calls.add(req.url);
          return http.Response('', 200);
        }),
      );

      await expectLater(
        downloadSigned(data, {
          'url': 'http://${FakeStorage.host}/k?X-Amz-Signature=signed',
          'file': {'size': 3},
        }),
        _refused(null),
      );
      await expectLater(
        uploadSigned(
          data,
          {
            'upload': 'up0',
            'url': 'http://${FakeStorage.host}/',
            'fields': {'key': 'k'},
          },
          [1, 2, 3],
          'application/octet-stream',
        ),
        _refused(null),
      );
      expect(calls, isEmpty);
    });
  });

  group('download sizes', () {
    test('a file over maxBytes is refused without downloading it', () async {
      final shared = JustCloudSharedFiles.using(api());
      final file = await shared.upload('Big', Uint8List(2048));
      server.storage.calls.clear();

      await expectLater(
        shared.download(file.id, maxBytes: 1024),
        _refused(413, contains('1 KB')),
      );
      expect(server.storage.calls, isEmpty);
      expect(await shared.download(file.id, maxBytes: 2048), hasLength(2048));
    });

    test('an answer longer than the file’s listed size is refused', () async {
      final files = JustCloudPlayerFiles.using(api());
      await files.upload('a.txt', utf8.encode('bee'));
      final key = 'players/dustline/${me()}/up0';
      server.storage.objects[key] = (bytes: Uint8List(10), type: 'text/plain');

      await expectLater(
        files.download('a.txt'),
        _refused(413, contains('listing')),
      );
      await expectLater(
        files.download('a.txt', maxBytes: 2),
        _refused(413, contains('2 bytes')),
      );
    });

    test('an answer with no length stops at the limit', () async {
      final endless = _Endless();
      final data = api(client: endless.client);

      await expectLater(
        downloadSigned(data, {
          'url': 'https://${FakeStorage.host}/k?X-Amz-Signature=signed',
          'file': {'size': 4096},
        }),
        _refused(413),
      );
      expect(endless.sent, lessThanOrEqualTo(6));
    });

    test('a game file that says it’s over 100 MB isn’t read', () async {
      final endless = _Endless(contentLength: maxGameFileBytes + 1);
      final files = JustCloudFiles(game: 'dustline', client: endless.client);

      await expectLater(
        files.download('levels/1.json', etag: 'a' * 32),
        _refused(413, contains('100.0 MB')),
      );
      expect(endless.sent, lessThanOrEqualTo(1));
    });

    test('a files.json past its limit isn’t read', () async {
      final endless = _Endless(contentLength: JustCloudFiles.maxListBytes + 1);
      final files = JustCloudFiles(game: 'dustline', client: endless.client);

      await expectLater(files.list(), _refused(413));
      expect(endless.sent, lessThanOrEqualTo(1));
    });
  });
}
