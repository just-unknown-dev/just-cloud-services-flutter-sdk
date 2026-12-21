import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:just_cloud_services_flutter_sdk/just_cloud_services_flutter_sdk.dart';
import 'package:just_cloud_services_flutter_sdk/src/config_file.dart';
import 'package:sign_in_with_apple_platform_interface/sign_in_with_apple_platform_interface.dart';

import 'fake_players.dart';

String _sha(String s) => sha256.convert(utf8.encode(s)).toString();

/// Apple's sheet in memory: it answers with a token carrying the nonce it
/// was given, as Apple's does, or as [answer] says.
class FakeApplePlatform extends SignInWithApplePlatform {
  FakeApplePlatform({this.answer});

  AuthorizationCredentialAppleID Function(String? nonce)? answer;
  String? askedNonce;
  List<AppleIDAuthorizationScopes>? askedScopes;

  @override
  Future<AuthorizationCredentialAppleID> getAppleIDCredential({
    required List<AppleIDAuthorizationScopes> scopes,
    WebAuthenticationOptions? webAuthenticationOptions,
    String? nonce,
    String? state,
  }) async {
    askedNonce = nonce;
    askedScopes = scopes;
    return answer?.call(nonce) ?? credential(googleToken('a-1', nonce!));
  }

  static AuthorizationCredentialAppleID credential(
    String? token, {
    String code = 'c-1',
  }) => AuthorizationCredentialAppleID(
    userIdentifier: 'a-1',
    givenName: null,
    familyName: null,
    authorizationCode: code,
    email: null,
    identityToken: token,
    state: null,
  );
}

/// An Apple sign-in in memory: tokens for [sub], with a nonce's SHA-256.
class FakeAppleSignIn implements AppleSignIn {
  FakeAppleSignIn(this.game, {this.sub = 'a-1', this.code = 'code-1'});

  final String game;
  String sub;
  String? code;

  @override
  Future<AppleAnswer?> returned() async => null;

  @override
  Future<AppleAnswer> start(AppleIntent intent) async {
    final nonce = newAppleNonce(game);
    return AppleAnswer(
      idToken: googleToken(sub, hashNonce(nonce)),
      nonce: nonce,
      code: code,
      intent: intent,
    );
  }
}

void main() {
  test("Apple's page: an ID token and a code in the address, no scopes, "
      "the nonce's SHA-256", () {
    final url = appleSignInUrl(
      servicesId: 'com.dustline.signin',
      redirectUri: appleReturnUrl,
      state: 'g=dustline&n=dustline.n&r=1',
      nonce: 'dustline.n',
    );
    expect(url.host, 'appleid.apple.com');
    expect(url.path, '/auth/authorize');
    expect(url.queryParameters, {
      'client_id': 'com.dustline.signin',
      'redirect_uri': 'https://cloudservices.justunknown.com/players/apple/',
      'response_type': 'code id_token',
      'response_mode': 'fragment',
      'nonce': _sha('dustline.n'),
      'state': 'g=dustline&n=dustline.n&r=1',
    });
    expect(hashNonce('dustline.n'), _sha('dustline.n'));
  });

  test("the state carries the game, where it waits and the nonce: the "
      "return page's check", () {
    final nonce = newAppleNonce('dustline');
    expect(nonce, startsWith('dustline.'));
    final state = Uri.splitQueryString(
      appleState('dustline', nonce, local: '127.0.0.1:47127'),
    );
    expect(state['g'], 'dustline');
    expect(state['local'], '127.0.0.1:47127');
    expect(state['n'], nonce);
    expect(state['r'], hasLength(32));
    expect(
      Uri.splitQueryString(appleState('dustline', nonce)).containsKey('local'),
      isFalse,
    );
  });

  test("Apple's answer: its state, its errors, its token's nonce, and its "
      'code', () {
    const state = 'g=dustline&n=dustline.n&r=1';
    final token = googleToken('a-1', _sha('dustline.n'));
    AppleAnswer check(Map<String, String> answer) => checkAppleAnswer(
      answer,
      state: state,
      nonce: 'dustline.n',
      intent: AppleIntent.signIn,
    );
    final ok = check({'state': state, 'id_token': token, 'code': 'c'});
    expect(ok.idToken, token);
    expect(ok.nonce, 'dustline.n');
    expect(ok.code, 'c');
    expect(check({'state': state, 'id_token': token}).code, isNull);

    Matcher says(String words) => throwsA(
      isA<PlayersException>().having((e) => e.message, 'message', words),
    );
    expect(
      () => check({'state': 'g=other', 'id_token': token}),
      says('That Apple sign-in wasn’t started here. Sign in again.'),
    );
    expect(
      () => check({'state': state, 'error': 'user_cancelled_authorize'}),
      says('Signing in with Apple was cancelled.'),
    );
    expect(() => check({'state': state}), says('Apple sent back no sign-in.'));
    // A token whose nonce is the nonce itself, or another's hash: refused.
    for (final other in ['dustline.n', _sha('dustline.m')]) {
      expect(
        () => check({'state': state, 'id_token': googleToken('a-1', other)}),
        says('That Apple sign-in wasn’t made for this game. Sign in again.'),
      );
    }
  });

  group("Apple's own sheet, on iOS and macOS", () {
    test('asks for no scopes, with the SHA-256 of a nonce for the game, and '
        'hands on its code', () async {
      final platform = FakeApplePlatform();
      final answer = await NativeAppleSignIn(
        game: 'dustline',
        platform: platform,
      ).start(AppleIntent.link);
      expect(platform.askedScopes, isEmpty);
      expect(answer.nonce, startsWith('dustline.'));
      expect(platform.askedNonce, _sha(answer.nonce));
      expect(answer.code, 'c-1');
      expect(answer.intent, AppleIntent.link);
    });

    test('cancelled, no token, and a token for another nonce', () async {
      Future<void> refused(FakeApplePlatform platform, String words) =>
          expectLater(
            NativeAppleSignIn(
              game: 'dustline',
              platform: platform,
            ).start(AppleIntent.signIn),
            throwsA(
              isA<PlayersException>().having(
                (e) => e.message,
                'message',
                words,
              ),
            ),
          );
      await refused(
        FakeApplePlatform(
          answer: (_) => throw const SignInWithAppleAuthorizationException(
            code: AuthorizationErrorCode.canceled,
            message: 'The user canceled.',
          ),
        ),
        'Signing in with Apple was cancelled.',
      );
      await refused(
        FakeApplePlatform(answer: (_) => FakeApplePlatform.credential(null)),
        'Apple sent back no sign-in.',
      );
      await refused(
        FakeApplePlatform(
          answer: (_) =>
              FakeApplePlatform.credential(googleToken('a-1', _sha('x'))),
        ),
        'That Apple sign-in wasn’t made for this game. Sign in again.',
      );
    });
  });

  group("Apple's page, on Android, Windows and Linux", () {
    Future<HttpClientResponse> post(Uri url, String body) async {
      final client = HttpClient();
      try {
        final req = await client.postUrl(url);
        req.write(body);
        return await req.close();
      } finally {
        client.close();
      }
    }

    test('the answer comes back through the return page, then 127.0.0.1, '
        'with its code', () async {
      late Uri opened;
      final signIn = LoopbackAppleSignIn(
        game: 'dustline',
        servicesId: 'com.dustline.signin',
        port: 47196,
        inApp: false,
        open: (url, {required inApp}) async {
          opened = url;
          // The return page checks the state's nonce hashes to the token's,
          // then sends the browser on to the game's page.
          final stateText = url.queryParameters['state']!;
          final state = Uri.splitQueryString(stateText);
          expect(state['g'], 'dustline');
          expect(state['local'], '127.0.0.1:47196');
          expect(_sha(state['n']!), url.queryParameters['nonce']);
          final answer = Uri(
            queryParameters: {
              'jcs': 'apple',
              'state': stateText,
              'id_token': googleToken('a-1', url.queryParameters['nonce']!),
              'code': 'c-9',
            },
          ).query;
          final done = Uri.parse('http://${state['local']}/done');
          expect((await post(done, answer)).statusCode, 204);
          return true;
        },
      );
      final answer = await signIn.start(AppleIntent.signIn);
      expect(opened.queryParameters['redirect_uri'], appleReturnUrl);
      expect(opened.queryParameters['client_id'], 'com.dustline.signin');
      expect(answer.code, 'c-9');
      expect(_sha(answer.nonce), nonceOf(answer.idToken));
    });

    test('a game with no Services ID says so', () {
      expect(
        () => LoopbackAppleSignIn(
          game: 'dustline',
          servicesId: '',
          inApp: false,
        ).start(AppleIntent.signIn),
        throwsA(
          isA<PlayersException>().having(
            (e) => e.message,
            'message',
            contains('Services ID'),
          ),
        ),
      );
    });

    test('Google waits on its own port: both can wait at once', () {
      expect(appleLoopbackPort, isNot(googleLoopbackPort));
    });
  });

  group('JustCloudAuth', () {
    late FakePlayers fake;
    late FakeAppleSignIn apple;
    late JustCloudAuth auth;
    setUp(() {
      fake = FakePlayers();
      apple = FakeAppleSignIn('dustline');
      auth = JustCloudAuth(
        game: 'dustline',
        apiUrl: 'https://players.example/',
        client: fake.client,
        sessions: MemorySessionStore(),
        apple: apple,
      );
    });

    test(
      'signs in with Apple, sending its code; again, the same player',
      () async {
        final first = await auth.signInWithApple();
        expect(first.methods, [SignInMethod.apple]);
        expect(first.isAnonymous, isFalse);
        expect(fake.appleCodes, ['code-1']);
        await auth.signOut();
        apple.code = null;
        expect((await auth.signInWithApple()).id, first.id);
        expect(fake.appleCodes, ['code-1', null]);
      },
    );

    test('links Apple to an anonymous player, who keeps their ID; an account '
        'with a player already is a 409', () async {
      final guest = await auth.signIn();
      final linked = await auth.linkApple();
      expect(linked.id, guest.id);
      expect(linked.methods, [SignInMethod.apple]);
      expect(auth.player.value!.isAnonymous, isFalse);

      await auth.signOut();
      await auth.signIn();
      await expectLater(
        auth.linkApple(),
        throwsA(isA<PlayersException>().having((e) => e.status, 'status', 409)),
      );
    });

    test("a username's email: added with its code, then a way in, and a "
        'forgotten password reset with another', () async {
      final me = await auth.signUpWithUsername('rooftop_rae', 'hunter22!');
      await expectLater(
        auth.addEmail('rae@example.com', password: 'a guess'),
        throwsA(isA<PlayersException>().having((e) => e.status, 'status', 403)),
      );
      expect(
        await auth.addEmail(' Rae@Example.com ', password: 'hunter22!'),
        isTrue,
      );
      final code = fake.inbox['rae@example.com']!;
      await expectLater(
        auth.verifyEmail('000000'),
        throwsA(
          isA<PlayersException>().having((e) => e.code, 'code', 'code-wrong'),
        ),
      );
      final confirmed = await auth.verifyEmail(code);
      expect(confirmed.email, 'rae@example.com');
      expect(auth.player.value!.email, 'rae@example.com');
      expect(
        await auth.addEmail('rae@example.com', password: 'hunter22!'),
        isFalse,
      );

      await auth.signOut();
      expect(
        (await auth.signInWithEmail('rae@example.com', 'hunter22!')).id,
        me.id,
      );

      // Forgotten: the same answer for an email no one has.
      await auth.requestPasswordReset('nobody@example.com');
      expect(fake.inbox, isEmpty);
      await auth.requestPasswordReset('rae@example.com');
      final reset = fake.inbox['rae@example.com']!;
      await auth.resetPassword('rae@example.com', reset, 'new-pass-1');
      expect(
        fake.sessions.containsValue(me.id),
        isFalse,
        reason: 'every session ends',
      );
      await expectLater(
        auth.signInWithEmail('rae@example.com', 'hunter22!'),
        throwsA(isA<PlayersException>().having((e) => e.status, 'status', 401)),
      );
      expect(
        (await auth.signInWithEmail('rae@example.com', 'new-pass-1')).id,
        me.id,
      );
      expect(
        fake.calls,
        containsAllInOrder([
          'POST me/email',
          'POST me/email/verify',
          'POST email/sign-in',
          'POST password/forgot',
          'POST password/reset',
        ]),
      );
    });
  });

  test('the config, the options and the file configure writes carry the '
      'Apple Services ID', () {
    final json =
        jsonDecode(
              File(
                'test/configured/just_cloud_services.json',
              ).readAsStringSync(),
            )
            as Map<String, dynamic>;
    expect(ConfigFile.fromJson(json).appleServicesId, isNull);
    json['appleServicesId'] = 'com.skyline.signin';
    final file = ConfigFile.fromJson(json);
    expect(file.appleServicesId, 'com.skyline.signin');
    final options = JustCloudOptions.fromConfig(
      json,
      platform: JustCloudPlatform.web,
    );
    expect(options.appleServicesId, 'com.skyline.signin');
    JustCloud.initialize(options);
    addTearDown(JustCloud.reset);
    expect(
      JustCloudAuth(apiUrl: 'https://players.example/').appleServicesId,
      'com.skyline.signin',
    );
  });
}
