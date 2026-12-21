import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:just_cloud_services_flutter_sdk/just_cloud_services_flutter_sdk.dart';

import 'fake_players.dart';

void main() {
  late FakePlayers players;
  late JustCloudPush push;
  final calls = <String>[];
  final bodies = <Object?>[];
  final answers = <(int, Map<String, Object?>)>[];
  final waits = <Duration>[];

  setUp(() async {
    players = FakePlayers();
    calls.clear();
    bodies.clear();
    answers.clear();
    waits.clear();
    final server = MockClient((req) async {
      calls.add('${req.method} ${req.url.path}');
      bodies.add(req.body.isEmpty ? null : jsonDecode(req.body));
      final (status, body) = answers.isEmpty
          ? (200, <String, Object?>{'devices': 1, 'topic': 'jcs-dustline'})
          : answers.removeAt(0);
      return http.Response(
        jsonEncode(body),
        status,
        headers: {'content-type': 'application/json'},
      );
    });
    final auth = JustCloudAuth(
      game: 'dustline',
      apiUrl: 'https://players.example/',
      sessions: MemorySessionStore(),
      client: players.client,
    );
    await auth.signIn();
    push = JustCloudPush.using(
      DataApi(
        auth,
        apiUrl: 'https://data.example',
        client: server,
        wait: (d) async => waits.add(d),
      ),
    );
  });

  test("the topic is the game's own, environment and all", () {
    expect(push.topic, 'jcs-dustline');
  });

  test('a token, or an FID, registered for Android; the answer says how '
      'many devices and the topic', () async {
    final first = await push.register('fcm-token-1');
    expect([first.devices, first.topic], [1, 'jcs-dustline']);
    answers.add((200, {'devices': 2, 'topic': 'jcs-dustline'}));
    expect(
      (await push.registerInstallation('cAbCdEfGhIjKlMnOpQrStU')).devices,
      2,
    );
    expect(calls, ['POST /v1/dustline/push', 'POST /v1/dustline/push']);
    expect(bodies, [
      {'id': 'fcm-token-1', 'kind': 'token', 'platform': 'android'},
      {'id': 'cAbCdEfGhIjKlMnOpQrStU', 'kind': 'fid', 'platform': 'android'},
    ]);
  });

  test("unregister: the player's own device gone, or removed: false", () async {
    answers.add((200, {'removed': true, 'devices': 0}));
    final gone = await push.unregister('fcm-token-1');
    expect([gone.removed, gone.devices, gone.topic], [true, 0, null]);
    expect(calls.single, 'POST /v1/dustline/push/remove');
    expect(bodies.single, {'id': 'fcm-token-1'});
    answers.add((200, {'removed': false, 'devices': 0}));
    expect((await push.unregister('fcm-token-1')).removed, isFalse);
  });

  test('refusals come back with their codes', () async {
    answers.add((
      429,
      {
        'errors': [
          'A device is registered at most once every 2 seconds: send it again.',
        ],
        'code': 'too-soon',
      },
    ));
    await expectLater(
      push.register('fcm-token-1'),
      throwsA(
        isA<DataException>()
            .having((e) => e.status, 'status', 429)
            .having((e) => e.code, 'code', 'too-soon'),
      ),
    );
    answers.add((
      403,
      {
        'errors': [
          'Push notifications are off for dustline. Its developer adds them in the dashboard.',
        ],
        'code': 'service-off',
      },
    ));
    await expectLater(
      push.register('fcm-token-1'),
      throwsA(
        isA<DataException>().having((e) => e.code, 'code', 'service-off'),
      ),
    );
  });
}
