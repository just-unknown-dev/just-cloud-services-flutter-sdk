import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:flutter_test/flutter_test.dart';
import 'package:just_cloud_services_flutter_sdk/just_cloud_services_flutter_sdk.dart';

import 'fake_players.dart';

void main() {
  test('nonces are for one game', () {
    final nonce = newNonce('dustline', Random(1));
    expect(nonce, startsWith('dustline.'));
    expect(nonce.length, 'dustline.'.length + 32);
    expect(newNonce('dustline'), isNot(newNonce('dustline')));
  });

  test("Google's page asks for an ID token and nothing else", () {
    final url = googleSignInUrl(
      clientId: 'client',
      redirectUri: googleReturnUrl,
      state: 'g=dustline&r=1',
      nonce: 'dustline.n',
    );
    expect(url.host, 'accounts.google.com');
    expect(url.queryParameters, {
      'client_id': 'client',
      'redirect_uri': 'https://cloudservices.justunknown.com/players/google/',
      'response_type': 'id_token',
      'scope': 'openid',
      'nonce': 'dustline.n',
      'state': 'g=dustline&r=1',
      'prompt': 'select_account',
    });
  });

  test("Google's answer: its state, its errors, and its token's nonce", () {
    final token = googleToken('1', 'dustline.n');
    expect(
      checkGoogleAnswer(
        {'state': 's', 'id_token': token},
        state: 's',
        nonce: 'dustline.n',
      ),
      token,
    );
    void refused(Map<String, String> answer, String message) => expect(
      () => checkGoogleAnswer(answer, state: 's', nonce: 'dustline.n'),
      throwsA(
        isA<PlayersException>().having((e) => e.message, 'message', message),
      ),
    );
    refused({
      'state': 'other',
      'id_token': token,
    }, 'That Google sign-in wasn’t started here. Sign in again.');
    refused({
      'state': 's',
      'error': 'access_denied',
    }, 'Signing in with Google was cancelled.');
    refused({
      'state': 's',
      'error': 'server_error',
    }, 'Google said: server_error.');
    refused({'state': 's'}, 'Google sent back no sign-in.');
    refused({
      'state': 's',
      'id_token': googleToken('1', 'hovercourier.n'),
    }, 'That Google sign-in wasn’t made for this game. Sign in again.');
    expect(nonceOf('not a token'), isNull);
  });

  group('the loopback page, on desktops and phones', () {
    Future<HttpClientResponse> browse(
      String method,
      Uri url, [
      String? body,
      String? origin,
    ]) async {
      final client = HttpClient();
      try {
        final req = await client.openUrl(method, url);
        if (origin != null) req.headers.set('origin', origin);
        if (body != null) req.write(body);
        return await req.close();
      } finally {
        client.close();
      }
    }

    test(
      "Google's answer comes back through the return page, then 127.0.0.1",
      () async {
        late Uri opened;
        final signIn = LoopbackGoogleSignIn(
          game: 'dustline',
          clientId: 'client',
          port: 47199,
          inApp: false,
          open: (url, {required inApp}) async {
            opened = url;
            // The return page reads the state, asks the player, and sends the
            // browser on to the game's page, whose script posts the #… part.
            final state = Uri.splitQueryString(url.queryParameters['state']!);
            expect(state['g'], 'dustline');
            expect(state['local'], '127.0.0.1:47199');
            final page = Uri.parse('http://${state['local']}/');
            final got = await browse('GET', page);
            expect(got.statusCode, 200);
            expect(await utf8.decodeStream(got), contains("fetch('/done'"));
            final done = page.resolve('/done');
            String answer(String stateText, String nonce) => Uri(
              queryParameters: {
                'jcs': 'google',
                'state': stateText,
                'id_token': googleToken('g-1', nonce),
              },
            ).query;
            final right = answer(
              url.queryParameters['state']!,
              url.queryParameters['nonce']!,
            );
            // Anything else posted first is refused, and the game keeps
            // waiting for its own answer.
            final other = answer('g=dustline&r=0', 'dustline.x');
            expect((await browse('POST', done, other)).statusCode, 400);
            expect((await browse('POST', done, 'x' * 20000)).statusCode, 413);
            // Another site's page can't post to it.
            final elsewhere = await browse(
              'POST',
              done,
              right,
              'https://evil.example',
            );
            expect(elsewhere.statusCode, 403);
            final ok = await browse(
              'POST',
              done,
              right,
              'http://127.0.0.1:47199',
            );
            expect(ok.statusCode, 204);
            return true;
          },
        );
        final answer = await signIn.start(GoogleIntent.link);
        expect(opened.queryParameters['redirect_uri'], googleReturnUrl);
        expect(answer.intent, GoogleIntent.link);
        expect(answer.nonce, startsWith('dustline.'));
        expect(nonceOf(answer.idToken), answer.nonce);
        expect(await signIn.returned(), isNull);
      },
    );

    test('a browser that will not open, and no client set up', () async {
      final signIn = LoopbackGoogleSignIn(
        game: 'dustline',
        clientId: 'client',
        port: 47198,
        inApp: false,
        open: (url, {required inApp}) async => false,
      );
      await expectLater(
        signIn.start(GoogleIntent.signIn),
        throwsA(isA<PlayersException>()),
      );
      expect(
        () => LoopbackGoogleSignIn(
          game: 'dustline',
          clientId: '',
          inApp: false,
        ).start(GoogleIntent.signIn),
        throwsA(isA<PlayersException>()),
      );
    });
  });
}
