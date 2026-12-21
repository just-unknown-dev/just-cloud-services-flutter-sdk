import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:just_cloud_services_flutter_sdk/just_cloud_services_flutter_sdk.dart';

import 'fake_players.dart';

/// Google, answering at once with a token for [sub].
class FakeGoogle implements GoogleSignIn {
  FakeGoogle(this.game, {this.sub = 'g-1'});

  final String game;
  String sub;
  GoogleAnswer? waiting;
  final started = <GoogleIntent>[];

  @override
  Future<GoogleAnswer?> returned() async {
    final answer = waiting;
    waiting = null;
    return answer;
  }

  @override
  Future<GoogleAnswer> start(GoogleIntent intent) async {
    started.add(intent);
    final nonce = newNonce(game);
    return GoogleAnswer(
      idToken: googleToken(sub, nonce),
      nonce: nonce,
      intent: intent,
    );
  }
}

void main() {
  late FakePlayers server;
  late MemorySessionStore store;
  late FakeGoogle google;
  late DateTime now;

  /// [sessions]: another device's.
  JustCloudAuth provider({MemorySessionStore? sessions}) => JustCloudAuth(
    game: 'dustline',
    apiUrl: 'https://players.example/',
    googleClientId: 'client',
    sessions: sessions ?? store,
    client: server.client,
    google: google,
    now: () => now,
  );

  Map<String, Object?> kept() =>
      jsonDecode(store.values['just_cloud.dustline.session']!)
          as Map<String, Object?>;

  setUp(() {
    server = FakePlayers();
    store = MemorySessionStore();
    google = FakeGoogle('dustline');
    now = DateTime.utc(2026, 12, 11, 10);
  });

  test(
    'signIn: a new anonymous player, then the same one on the next start',
    () async {
      final first = provider();
      await first.initialize();
      expect(first.isSignedIn, isFalse);
      final user = await first.signIn();
      expect(user.id, server.players.keys.single);
      expect(
        user.defaultName,
        'Player ${user.id.substring(0, 6).toUpperCase()}',
      );
      expect(first.isSignedIn, isTrue);
      expect(kept()['anonymous'], isTrue);
      // Already signed in: no call.
      final calls = server.calls.length;
      expect((await first.signIn()).id, user.id);
      expect(server.calls.length, calls);

      final again = provider();
      await again.initialize();
      expect((await again.signIn()).id, user.id);
      expect(server.calls.last, 'POST session');
      expect(server.players, hasLength(1));
    },
  );

  test(
    'an anonymous player whose session ended is replaced; anyone else must sign in',
    () async {
      final p = provider();
      final first = await p.signIn();
      server.sessions.clear();
      final replaced = await provider().signIn();
      expect(replaced.id, isNot(first.id));

      final named = provider();
      await named.signUpWithUsername('Ana', 'password one');
      expect(kept()['anonymous'], isFalse);
      server.sessions.clear();
      final next = provider();
      await expectLater(
        next.signIn(),
        throwsA(isA<PlayersException>().having((e) => e.status, 'status', 401)),
      );
      expect(store.values, isEmpty, reason: 'the ended session is forgotten');
      expect(next.isSignedIn, isFalse);
    },
  );

  test('usernames: sign up, sign in, wrong password, change it', () async {
    final p = provider();
    final ana = await p.signUpWithUsername('Ana', 'password one');
    expect(ana.username, 'Ana');
    // Never the username, which is half of a sign-in.
    expect(
      p.player.value!.defaultName,
      'Player ${ana.id.substring(0, 6).toUpperCase()}',
    );
    await expectLater(
      provider().signUpWithUsername('ana', 'another one'),
      throwsA(
        isA<PlayersException>()
            .having((e) => e.status, 'status', 409)
            .having((e) => e.message, 'message', 'The username ana is taken.'),
      ),
    );
    await expectLater(
      p.changePassword('wrong', 'password two'),
      throwsA(isA<PlayersException>().having((e) => e.status, 'status', 403)),
    );
    final elsewhere = provider(sessions: MemorySessionStore());
    await elsewhere.signInWithUsername('ana', 'password one');
    final before = await p.accessToken();
    await p.changePassword('password one', 'password two');
    // The access token from before can't add a way in: the answer's is kept.
    final after = await p.accessToken();
    expect(after, isNot(before));
    server.passwordAnswersToken = false; // A server before 1.4.0.
    await p.changePassword('password two', 'password two');
    expect(await p.accessToken(), after);
    final other = provider(sessions: MemorySessionStore());
    await expectLater(
      other.signInWithUsername('ana', 'password one'),
      throwsA(isA<PlayersException>().having((e) => e.status, 'status', 401)),
    );
    expect((await other.signInWithUsername('ANA', 'password two')).id, ana.id);
    // This device stays signed in; the other one signs in again.
    now = now.add(const Duration(hours: 2));
    expect(await p.accessToken(), isNotEmpty);
    await expectLater(
      elsewhere.accessToken(),
      throwsA(isA<PlayersException>().having((e) => e.status, 'status', 401)),
    );
  });

  test('signing out everywhere ends every device\'s session', () async {
    final p = provider();
    await p.signUpWithUsername('bea', 'password one');
    final elsewhere = provider(sessions: MemorySessionStore());
    await elsewhere.signInWithUsername('bea', 'password one');
    await p.signOutEverywhere();
    expect(p.isSignedIn, isFalse);
    expect(store.values, isEmpty);
    expect(server.sessions, isEmpty);
    now = now.add(const Duration(hours: 2));
    await expectLater(
      elsewhere.accessToken(),
      throwsA(isA<PlayersException>().having((e) => e.status, 'status', 401)),
    );
  });

  test("signing in as someone else ends this device's old session", () async {
    final p = provider();
    await p.signIn();
    final anonymousSession = kept()['token'];
    await p.signInWithGoogle();
    expect(google.started, [GoogleIntent.signIn]);
    expect(server.sessions.containsKey(anonymousSession), isFalse);
    expect(p.player.value!.methods, [SignInMethod.google]);
    expect(kept()['anonymous'], isFalse);
  });

  test('linking keeps the player; a taken Google account is a 409', () async {
    final p = provider();
    final user = await p.signIn();
    final linked = await p.linkGoogle();
    expect(linked.id, user.id);
    expect(linked.methods, [SignInMethod.google]);
    expect(kept()['anonymous'], isFalse, reason: 'no longer only this device');
    final named = await p.linkUsername('Dee', 'password one');
    expect(named.methods, [SignInMethod.google, SignInMethod.username]);
    expect(p.player.value!.defaultName, startsWith('Player '));

    final other = provider()..player.value = null;
    store.values.clear();
    await other.signIn();
    await expectLater(
      other.linkGoogle(),
      throwsA(isA<PlayersException>().having((e) => e.status, 'status', 409)),
    );
  });

  test(
    'access tokens are renewed when nearly out, once for many callers',
    () async {
      final p = provider();
      await p.signIn();
      final token = await p.accessToken();
      expect(await p.accessToken(), token);
      now = now.add(const Duration(minutes: 59, seconds: 1));
      final calls = server.calls.length;
      final renewed = await Future.wait([
        p.accessToken(),
        p.accessToken(),
        p.accessToken(),
      ]);
      expect(renewed.toSet(), hasLength(1));
      expect(renewed.first, isNot(token));
      expect(server.calls.sublist(calls), ['POST session']);

      store.values.clear();
      expect(
        provider().accessToken(),
        throwsA(
          isA<PlayersException>().having(
            (e) => e.message,
            'message',
            'Sign in first.',
          ),
        ),
      );
    },
  );

  test('signing out and deleting forget the player here', () async {
    final p = provider();
    await p.signIn();
    final session = kept()['token'];
    await p.signOut();
    expect(p.isSignedIn, isFalse);
    expect(store.values, isEmpty);
    expect(server.sessions.containsKey(session), isFalse);

    final q = provider();
    final user = await q.signIn();
    await q.deleteAccount();
    expect(server.players.containsKey(user.id), isFalse);
    expect(q.isSignedIn, isFalse);
    expect(store.values, isEmpty);
  });

  test(
    "the player's data as a file: asked for, being made, then its link",
    () async {
      final p = provider();
      await expectLater(
        p.dataExport(),
        throwsA(anything),
        reason: 'signed out',
      );
      final user = await p.signIn();
      server.calls.clear();
      final none = await p.dataExport();
      expect(none.state, DataExportState.none);
      expect([
        none.asked,
        none.bytes,
        none.until,
        none.url,
      ], everyElement(isNull));

      final asked = await p.requestDataExport();
      expect(asked.state, DataExportState.making);
      expect(asked.asked, DateTime.utc(2026, 12, 21, 10));
      expect(asked.url, isNull);
      server.exports[user.id] = {
        'state': 'ready',
        'asked': '2026-12-21T10:00:00Z',
        'bytes': 18432,
        'until': '2026-12-22T10:00:00Z',
        'url': 'https://files.example/exports/x.json?signed=1',
      };
      final ready = await p.dataExport();
      expect(ready.state, DataExportState.ready);
      expect(ready.bytes, 18432);
      expect(ready.until, DateTime.utc(2026, 12, 22, 10));
      expect(
        ready.url,
        Uri.parse('https://files.example/exports/x.json?signed=1'),
      );
      expect(server.calls, [
        'GET me/export',
        'POST me/export',
        'GET me/export',
      ]);

      // From a server that knows no exports.
      server.exports[user.id] = {'player': user.id};
      await expectLater(p.dataExport(), throwsA(isA<PlayersException>()));
    },
  );

  test('deleting goes with the kept session: with player accounts off, or '
      'the access token run out', () async {
    final p = provider();
    final user = await p.signIn();
    server.accountsOff = true;
    now = now.add(const Duration(hours: 2)); // the access token has run out
    await expectLater(
      p.accessToken(),
      throwsA(
        isA<PlayersException>()
            .having((e) => e.status, 'status', 403)
            .having((e) => e.code, 'code', 'accounts-off'),
      ),
    );
    server.calls.clear();
    await p.deleteAccount();
    expect(server.calls, ['DELETE me']);
    expect(server.players.containsKey(user.id), isFalse);
    expect(p.isSignedIn, isFalse);
    expect(store.values, isEmpty);

    // A session that has ended: signed out here, and said so.
    server.accountsOff = false;
    final q = provider();
    await q.signIn();
    server.sessions.clear();
    await expectLater(
      q.deleteAccount(),
      throwsA(isA<PlayersException>().having((e) => e.status, 'status', 401)),
    );
    expect(q.isSignedIn, isFalse);
    expect(store.values, isEmpty);
  });

  test('signing out never throws, even with no address', () async {
    final p = provider();
    await p.signIn();
    final none = JustCloudAuth(game: 'dustline', apiUrl: '', sessions: store);
    await none.signOut();
    expect(store.values, isEmpty);

    await p.signIn();
    server.down = 500;
    await p.signOut();
    expect(p.isSignedIn, isFalse);
    expect(store.values, isEmpty);
  });

  test(
    'web: initialize finishes a Google sign-in that left the page',
    () async {
      final nonce = newNonce('dustline');
      google.waiting = GoogleAnswer(
        idToken: googleToken('g-9', nonce),
        nonce: nonce,
        intent: GoogleIntent.signIn,
      );
      final p = provider();
      await p.initialize();
      expect(p.isSignedIn, isTrue);
      expect(p.player.value!.methods, [SignInMethod.google]);
      expect(p.googleError, isNull);

      // A token made for another game is refused, and said why.
      final other = newNonce('hovercourier');
      google.waiting = GoogleAnswer(
        idToken: googleToken('g-9', other),
        nonce: other,
        intent: GoogleIntent.signIn,
      );
      final q = provider();
      store.values.clear();
      await q.initialize();
      expect(q.isSignedIn, isFalse);
      expect(q.googleError!.status, 401);
    },
  );

  test('a server that is down, or none set', () async {
    server.down = 503;
    await expectLater(
      provider().signIn(),
      throwsA(isA<PlayersException>().having((e) => e.status, 'status', 503)),
    );
    expect(
      () =>
          JustCloudAuth(game: 'dustline', apiUrl: '', sessions: store).signIn(),
      throwsStateError,
    );
  });
}
