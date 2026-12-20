import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:google_sign_in_platform_interface/google_sign_in_platform_interface.dart';
import 'package:just_cloud_services_flutter_sdk/just_cloud_services_flutter_sdk.dart';

import 'fake_players.dart';

/// Credential Manager's sheet, as `google_sign_in_android` gives it: each
/// sign-in's `init`, then what [answer] says for it.
class _FakeGoogle extends GoogleSignInPlatform {
  _FakeGoogle(this.answer);

  final FutureOr<AuthenticationResults> Function(InitParameters init) answer;
  final inits = <InitParameters>[];

  @override
  Future<void> init(InitParameters params) async => inits.add(params);

  @override
  Future<AuthenticationResults> authenticate(
    AuthenticateParameters params,
  ) async => answer(inits.last);

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

AuthenticationResults _results(String? idToken) => AuthenticationResults(
  user: const GoogleSignInUserData(email: 'player@example.com', id: '1'),
  authenticationTokens: AuthenticationTokenData(idToken: idToken),
);

/// The token Google makes for the nonce it was given.
AuthenticationResults _signed(InitParameters init) =>
    _results(googleToken('g1', init.nonce!));

Matcher _says(String message) => throwsA(
  isA<PlayersException>().having((e) => e.message, 'message', message),
);

void main() {
  test('Android uses the sheet; desktops and iOS the loopback page', () {
    expect(
      createGoogleSignIn(game: 'dustline', clientId: 'web', android: true),
      isA<AndroidGoogleSignIn>(),
    );
    expect(
      createGoogleSignIn(game: 'dustline', clientId: 'web', android: false),
      isA<LoopbackGoogleSignIn>(),
    );
  });

  group("Google's own sheet, on Android", () {
    test('asks for a token for the players’ client, with a new nonce each '
        'time', () async {
      final google = _FakeGoogle(_signed);
      final signIn = AndroidGoogleSignIn(
        game: 'dustline',
        clientId: 'players-web-client',
        platform: () => google,
      );
      final first = await signIn.start(GoogleIntent.signIn);
      final second = await signIn.start(GoogleIntent.link);

      expect(google.inits.map((i) => i.serverClientId), [
        'players-web-client',
        'players-web-client',
      ]);
      expect(google.inits.map((i) => i.clientId), [null, null]);
      expect(first.nonce, startsWith('dustline.'));
      expect(second.nonce, startsWith('dustline.'));
      expect(second.nonce, isNot(first.nonce));
      expect(google.inits.map((i) => i.nonce), [first.nonce, second.nonce]);
      expect(nonceOf(first.idToken), first.nonce);
      expect(first.intent, GoogleIntent.signIn);
      expect(second.intent, GoogleIntent.link);
      expect(await signIn.returned(), isNull);
    });

    test('takes only a token made with its own nonce', () async {
      Future<void> refused(
        AuthenticationResults Function(InitParameters) answer,
        String message,
      ) => expectLater(
        AndroidGoogleSignIn(
          game: 'dustline',
          clientId: 'web',
          platform: () => _FakeGoogle(answer),
        ).start(GoogleIntent.signIn),
        _says(message),
      );
      await refused(
        (_) => _results(googleToken('g1', 'dustline.someone-elses')),
        'That Google sign-in wasn’t made for this game. Sign in again.',
      );
      await refused(
        (i) => _results(googleToken('g1', 'hovercourier.${i.nonce}')),
        'That Google sign-in wasn’t made for this game. Sign in again.',
      );
      await refused((_) => _results(null), 'Google sent back no sign-in.');
      await refused((_) => _results(''), 'Google sent back no sign-in.');
    });

    test("Google's problems, in words a player or developer can act "
        'on', () async {
      const setUp =
          'Google sign-in isn’t set up for this app on Android: it needs an '
          'Android OAuth client for its package name and signing key, in the '
          'same Google Cloud project as the players’ client. Or this device '
          'has no Google Play services.';
      Future<void> says(GoogleSignInException problem, String message) =>
          expectLater(
            AndroidGoogleSignIn(
              game: 'dustline',
              clientId: 'web',
              platform: () => _FakeGoogle((_) => throw problem),
            ).start(GoogleIntent.signIn),
            _says(message),
          );
      await says(
        const GoogleSignInException(code: GoogleSignInExceptionCode.canceled),
        'Signing in with Google was cancelled.',
      );
      await says(
        const GoogleSignInException(
          code: GoogleSignInExceptionCode.interrupted,
        ),
        'Signing in with Google was interrupted. Try again.',
      );
      await says(
        const GoogleSignInException(
          code: GoogleSignInExceptionCode.uiUnavailable,
        ),
        'Google’s sign-in couldn’t open just now. Try again.',
      );
      // How a missing or wrong Android OAuth client shows.
      await says(
        const GoogleSignInException(
          code: GoogleSignInExceptionCode.unknownError,
          description: '[28444] Developer console is not set up correctly.',
        ),
        setUp,
      );
      await says(
        const GoogleSignInException(
          code: GoogleSignInExceptionCode.unknownError,
          description: 'No credential available: no credentials',
        ),
        setUp,
      );
      await says(
        const GoogleSignInException(
          code: GoogleSignInExceptionCode.providerConfigurationError,
        ),
        setUp,
      );
      await says(
        const GoogleSignInException(
          code: GoogleSignInExceptionCode.unknownError,
          description: 'Something odd',
        ),
        'Signing in with Google didn’t work (Something odd). Try again.',
      );
    });

    test('a game without the players’ client ID never asks Google', () async {
      final google = _FakeGoogle(_signed);
      await expectLater(
        AndroidGoogleSignIn(
          game: 'dustline',
          clientId: '',
          platform: () => google,
        ).start(GoogleIntent.signIn),
        _says('Google sign-in isn’t set up for this game yet.'),
      );
      expect(google.inits, isEmpty);
    });

    test('a build without the Android plugin says so', () async {
      // GoogleSignInPlatform's placeholder, when nothing registered one.
      await expectLater(
        AndroidGoogleSignIn(
          game: 'dustline',
          clientId: 'web',
          platform: () => _FakeGoogle((_) => throw UnimplementedError()),
        ).start(GoogleIntent.signIn),
        _says('Google sign-in isn’t in this build of the game.'),
      );
    });

    test('sign-ins run one at a time, each with its own nonce', () async {
      final sheet = Completer<void>();
      var sheets = 0;
      final google = _FakeGoogle((init) async {
        if (++sheets == 1) await sheet.future;
        return _signed(init);
      });
      final signIn = AndroidGoogleSignIn(
        game: 'dustline',
        clientId: 'web',
        platform: () => google,
      );
      final first = signIn.start(GoogleIntent.signIn);
      final second = signIn.start(GoogleIntent.link);
      await pumpEventQueue();
      expect(google.inits, hasLength(1), reason: 'the second waits');
      sheet.complete();
      final answers = await Future.wait([first, second]);
      expect(nonceOf(answers[0].idToken), answers[0].nonce);
      expect(nonceOf(answers[1].idToken), answers[1].nonce);
      expect(answers[1].nonce, isNot(answers[0].nonce));
    });

    test('one that failed doesn’t hold up the next', () async {
      var calls = 0;
      final google = _FakeGoogle((init) {
        if (++calls == 1) {
          throw const GoogleSignInException(
            code: GoogleSignInExceptionCode.canceled,
          );
        }
        return _signed(init);
      });
      final signIn = AndroidGoogleSignIn(
        game: 'dustline',
        clientId: 'web',
        platform: () => google,
      );
      await expectLater(
        signIn.start(GoogleIntent.signIn),
        throwsA(isA<PlayersException>()),
      );
      expect((await signIn.start(GoogleIntent.signIn)).idToken, isNotEmpty);
    });
  });
}
