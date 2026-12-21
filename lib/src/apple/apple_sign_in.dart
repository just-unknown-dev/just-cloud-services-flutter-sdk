/// Sign in with Apple for players: what every platform shares.
library;

import 'dart:convert';

import 'package:crypto/crypto.dart';

import '../google/google_sign_in.dart' show newNonce, nonceOf, randomHex;
import '../players_api.dart';

/// What an Apple sign-in is for, once Apple answers.
enum AppleIntent {
  /// Sign in as that Apple Account's player, or make one.
  signIn,

  /// Add the Apple Account to the signed-in player.
  link,
}

/// Apple's answer: an ID token for the game's app or Services ID, whose
/// nonce is [nonce]'s SHA-256, and the code the players API exchanges to
/// revoke the account's tokens when the player is deleted.
class AppleAnswer {
  const AppleAnswer({
    required this.idToken,
    required this.nonce,
    required this.intent,
    this.code,
  });

  final String idToken;

  /// The nonce itself, `{game}.{random}`: the token has its SHA-256.
  final String nonce;
  final String? code;
  final AppleIntent intent;
}

/// Gets an Apple ID token for a game's player, each platform its own way.
abstract interface class AppleSignIn {
  /// Web: the answer Apple sent back to this page, for a sign-in started
  /// before the page left for Apple's. Null when there's none, and on other
  /// platforms. Throws [PlayersException] when it can't be used.
  Future<AppleAnswer?> returned();

  /// Native: Apple's answer. Web: leaves the page for Apple's, so it never
  /// completes: [returned] has the answer when the game starts again.
  Future<AppleAnswer> start(AppleIntent intent);
}

/// A nonce for [game], as for Google: the players API and the return page
/// only take tokens whose nonce is the SHA-256 of one that starts with
/// `{game}.`.
String newAppleNonce(String game) => newNonce(game);

/// [nonce]'s SHA-256, in hex: what Apple puts in the token.
String hashNonce(String nonce) => sha256.convert(utf8.encode(nonce)).toString();

/// Apple's sign-in page, asking for an ID token and a code straight back in
/// the address (`response_mode=fragment`, which Apple allows only with no
/// scopes: the players API keeps the account's ID, never its email or name).
/// [state] carries the nonce itself as `n`, for the return page's check.
Uri appleSignInUrl({
  required String servicesId,
  required String redirectUri,
  required String state,
  required String nonce,
}) => Uri.https('appleid.apple.com', '/auth/authorize', {
  'client_id': servicesId,
  'redirect_uri': redirectUri,
  'response_type': 'code id_token',
  'response_mode': 'fragment',
  'nonce': hashNonce(nonce),
  'state': state,
});

/// The `state` for an Apple sign-in through its web page: the game ([game]),
/// where on this device the game waits, if anywhere ([local]), the nonce
/// ([nonce]), and a random part.
String appleState(String game, String nonce, {String? local}) => Uri(
  queryParameters: {'g': game, 'local': ?local, 'n': nonce, 'r': randomHex(16)},
).query;

/// Checks what Apple sent back, through the return page (an address's `#…`
/// part, as a query string), against what was asked for: the answer.
AppleAnswer checkAppleAnswer(
  Map<String, String> answer, {
  required String state,
  required String nonce,
  required AppleIntent intent,
}) {
  if (answer['state'] != state) {
    throw const PlayersException(null, [
      'That Apple sign-in wasn’t started here. Sign in again.',
    ]);
  }
  final error = answer['error'];
  if (error != null) {
    throw PlayersException(null, [
      error == 'user_cancelled_authorize'
          ? 'Signing in with Apple was cancelled.'
          : 'Apple said: $error.',
    ]);
  }
  final token = answer['id_token'];
  if (token == null || token.isEmpty) {
    throw const PlayersException(null, ['Apple sent back no sign-in.']);
  }
  if (nonceOf(token) != hashNonce(nonce)) {
    throw const PlayersException(null, [
      'That Apple sign-in wasn’t made for this game. Sign in again.',
    ]);
  }
  final code = answer['code'];
  return AppleAnswer(
    idToken: token,
    nonce: nonce,
    code: code == null || code.isEmpty ? null : code,
    intent: intent,
  );
}
