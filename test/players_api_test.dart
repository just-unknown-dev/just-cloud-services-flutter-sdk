import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:just_cloud_services_flutter_sdk/just_cloud_services_flutter_sdk.dart';

void main() {
  test('calls /v1/{game}/…, with the body and the bearer token', () async {
    final seen = <http.Request>[];
    final api = PlayersApi(
      baseUrl: Uri.parse('https://abc.lambda-url.ap-southeast-2.on.aws'),
      game: 'dustline',
      client: MockClient((req) async {
        seen.add(req);
        return http.Response(
          jsonEncode({
            'player': {
              'id': 'a' * 26,
              'created': '2026-12-11T10:00:00.000Z',
              'methods': ['username', 'later-method'],
              'username': 'Ana',
            },
          }),
          200,
        );
      }),
    );
    final player = await api.linkUsername('access', 'Ana', 'password one');
    expect(player.id, 'a' * 26);
    expect(player.username, 'Ana');
    expect(player.created, DateTime.utc(2026, 12, 11, 10));
    expect(player.methods, [
      SignInMethod.username,
    ], reason: 'unknown methods are skipped');
    expect(player.isAnonymous, isFalse);
    final req = seen.single;
    expect(
      req.url.toString(),
      'https://abc.lambda-url.ap-southeast-2.on.aws/v1/dustline/link/username',
    );
    expect(req.headers['authorization'], 'Bearer access');
    expect(req.headers['content-type'], startsWith('application/json'));
    expect(jsonDecode(req.body), {
      'username': 'Ana',
      'password': 'password one',
    });
  });

  test(
    'an address with a path, as through CloudFront from 1.3.0, keeps it',
    () async {
      for (final base in [
        'https://cloudservices.justunknown.com/api/players',
        'https://cloudservices.justunknown.com/api/players/',
      ]) {
        final seen = <Uri>[];
        final api = PlayersApi(
          baseUrl: Uri.parse(base),
          game: 'dustline',
          client: MockClient((req) async {
            seen.add(req.url);
            return http.Response(jsonEncode({'ok': true}), 200);
          }),
        );
        await api.signOut('session');
        expect(
          seen.single.toString(),
          'https://cloudservices.justunknown.com/api/players/v1/dustline/sign-out',
          reason: base,
        );
      }
    },
  );

  test("the server's own words, or a plain one", () async {
    PlayersApi answering(http.Response response) => PlayersApi(
      baseUrl: Uri.parse('https://players.example/'),
      game: 'dustline',
      client: MockClient((_) async => response),
    );
    await expectLater(
      answering(
        http.Response(
          jsonEncode({
            'errors': ['Player accounts are off for dustline.'],
          }),
          403,
        ),
      ).anonymous(),
      throwsA(
        isA<PlayersException>()
            .having((e) => e.status, 'status', 403)
            .having(
              (e) => e.message,
              'message',
              'Player accounts are off for dustline.',
            ),
      ),
    );
    await expectLater(
      answering(http.Response('<html>', 502)).anonymous(),
      throwsA(
        isA<PlayersException>().having(
          (e) => e.message,
          'message',
          'Just Cloud Services said 502. Try again.',
        ),
      ),
    );
    await expectLater(
      answering(http.Response(jsonEncode({'player': 'nope'}), 200)).anonymous(),
      throwsA(isA<PlayersException>()),
    );
    final offline = PlayersApi(
      baseUrl: Uri.parse('https://players.example/'),
      game: 'dustline',
      client: MockClient((_) => throw http.ClientException('no network')),
    );
    await expectLater(
      offline.anonymous(),
      throwsA(
        isA<PlayersException>()
            .having((e) => e.status, 'status', isNull)
            .having(
              (e) => e.message,
              'message',
              contains('Couldn’t reach Just Cloud Services'),
            ),
      ),
    );
  });

  test('a sign-in: the player and both tokens', () async {
    final api = PlayersApi(
      baseUrl: Uri.parse('https://players.example/'),
      game: 'dustline',
      client: MockClient(
        (_) async => http.Response(
          jsonEncode({
            'player': {
              'id': 'b' * 26,
              'created': 'x',
              'methods': ['anonymous'],
            },
            'accessToken': 'access',
            'expiresIn': 3600,
            'sessionToken': '${'b' * 26}.secret',
          }),
          200,
        ),
      ),
    );
    final signedIn = await api.anonymous();
    expect(signedIn.player.isAnonymous, isTrue);
    expect(signedIn.player.created, isNull);
    expect(signedIn.expiresIn, const Duration(hours: 1));
    expect(signedIn.sessionToken, endsWith('.secret'));
  });

  group('a busy service, and deleting with the kept session', () {
    late List<http.Response> answers;
    late List<http.Request> seen;
    late List<Duration> waits;

    PlayersApi api() => PlayersApi(
      baseUrl: Uri.parse('https://players.example/'),
      game: 'dustline',
      client: MockClient((req) async {
        seen.add(req);
        return answers.removeAt(0);
      }),
      wait: (d) async => waits.add(d),
    );

    http.Response busy() => http.Response(
      jsonEncode({
        'errors': ['The service is busy: try again in a moment.'],
      }),
      503,
      headers: {'retry-after': '1'},
    );

    http.Response signedIn() => http.Response(
      jsonEncode({
        'player': {
          'id': 'c' * 26,
          'methods': ['anonymous'],
        },
        'accessToken': 'access',
        'expiresIn': 3600,
        'sessionToken': 'session',
      }),
      200,
    );

    Matcher refused(int status, {String? code}) => throwsA(
      isA<PlayersException>()
          .having((e) => e.status, 'status', status)
          .having((e) => e.code, 'code', code),
    );

    setUp(() {
      seen = [];
      waits = [];
    });

    test('a busy service is tried again, up to 3 times in all', () async {
      answers = [busy(), busy(), signedIn()];
      expect((await api().anonymous()).sessionToken, 'session');
      expect(seen, hasLength(3));
      expect(waits, [const Duration(seconds: 1), const Duration(seconds: 2)]);

      seen.clear();
      answers = [busy(), busy(), busy()];
      await expectLater(api().refresh('session'), refused(503));
      expect(seen, hasLength(3));

      // A 503 that doesn't say when to try again won't change: Google
      // sign-in not set up.
      seen.clear();
      answers = [
        http.Response(
          jsonEncode({
            'errors': ["Google sign-in for players isn't set up yet."],
          }),
          503,
        ),
      ];
      await expectLater(api().anonymous(), refused(503));
      expect(seen, hasLength(1));
    });

    test('a Google sign-in or link, and a password change, go once: a '
        'token works once, and wrong passwords are counted', () async {
      for (final call in <Future<Object?> Function(PlayersApi)>[
        (a) => a.google('id-token', 'dustline.nonce'),
        (a) => a.linkGoogle('access', 'id-token', 'dustline.nonce'),
        (a) => a.changePassword('access', 'old password', 'new password'),
      ]) {
        seen.clear();
        answers = [busy()];
        await expectLater(call(api()), refused(503));
        expect(seen, hasLength(1));
      }
    });

    test('deleting with a session token: in the body, with no '
        'Authorization', () async {
      answers = [
        busy(),
        http.Response(jsonEncode({'deleted': true}), 200),
      ];
      await api().deleteMe(null, sessionToken: 'session');
      expect(seen, hasLength(2), reason: 'a deletion can be finished');
      final req = seen.last;
      expect(req.method, 'DELETE');
      expect(req.url.path, '/v1/dustline/me');
      expect(req.headers.containsKey('authorization'), isFalse);
      expect(jsonDecode(req.body), {'sessionToken': 'session'});

      answers = [
        http.Response(jsonEncode({'deleted': true}), 200),
      ];
      await api().deleteMe('access');
      expect(seen.last.headers['authorization'], 'Bearer access');
      expect(seen.last.body, isEmpty);
      expect(() => api().deleteMe(null), throwsArgumentError);
    });

    test("a refusal's code, when it has one", () async {
      answers = [
        http.Response(
          jsonEncode({
            'errors': ['The username ana is taken.'],
            'code': 'taken',
          }),
          409,
        ),
      ];
      await expectLater(
        api().signUpWithUsername('ana', 'password one'),
        refused(409, code: 'taken'),
      );
      answers = [
        http.Response(
          jsonEncode({
            'errors': ['Wrong username or password.'],
          }),
          401,
        ),
      ];
      await expectLater(
        api().signInWithUsername('ana', 'password two'),
        refused(401),
      );
    });
  });
}
