/// Google sign-in for players: what every platform shares.
library;

import 'dart:convert';
import 'dart:math';

import '../players_api.dart';

/// What a Google sign-in is for, once Google answers.
enum GoogleIntent {
  /// Sign in as that Google account's player, or make one.
  signIn,

  /// Add the Google account to the signed-in player.
  link,
}

/// Google's answer: an ID token for the players' OAuth client, made with
/// [nonce].
class GoogleAnswer {
  const GoogleAnswer({
    required this.idToken,
    required this.nonce,
    required this.intent,
  });

  final String idToken;
  final String nonce;
  final GoogleIntent intent;
}

/// Gets a Google ID token for a game's player, each platform its own way.
abstract interface class GoogleSignIn {
  /// Web: the answer Google sent back to this page, for a sign-in started
  /// before the page left for Google's. Null when there's none, and on other
  /// platforms. Throws [PlayersException] when it can't be used.
  Future<GoogleAnswer?> returned();

  /// Native: Google's answer. Web: leaves the page for Google's, so it
  /// never completes: [returned] has the answer when the game starts again.
  Future<GoogleAnswer> start(GoogleIntent intent);
}

/// A nonce for [game]: the players API and the return page only accept
/// tokens whose nonce starts with `{game}.`.
String newNonce(String game, [Random? random]) =>
    '$game.${randomHex(16, random)}';

String randomHex(int bytes, [Random? random]) {
  final r = random ?? Random.secure();
  return [
    for (var i = 0; i < bytes; i++)
      r.nextInt(256).toRadixString(16).padLeft(2, '0'),
  ].join();
}

/// Google's sign-in page, asking for an ID token straight back. Only
/// `openid`: the players API keeps the account's ID, never its email or name.
Uri googleSignInUrl({
  required String clientId,
  required String redirectUri,
  required String state,
  required String nonce,
}) => Uri.https('accounts.google.com', '/o/oauth2/v2/auth', {
  'client_id': clientId,
  'redirect_uri': redirectUri,
  'response_type': 'id_token',
  'scope': 'openid',
  'nonce': nonce,
  'state': state,
  'prompt': 'select_account',
});

/// The nonce in an ID token's claims, without checking its signature (the
/// players API does that).
String? nonceOf(String idToken) {
  final parts = idToken.split('.');
  if (parts.length != 3) return null;
  try {
    final claims = jsonDecode(
      utf8.decode(base64Url.decode(base64Url.normalize(parts[1]))),
    );
    return claims is Map && claims['nonce'] is String
        ? claims['nonce'] as String
        : null;
  } on Object {
    return null;
  }
}

/// Checks what Google sent back (an address's `#…` part, as a query string)
/// against what was asked for, and returns its ID token.
String checkGoogleAnswer(
  Map<String, String> answer, {
  required String state,
  required String nonce,
}) {
  if (answer['state'] != state) {
    throw const PlayersException(null, [
      'That Google sign-in wasn’t started here. Sign in again.',
    ]);
  }
  final error = answer['error'];
  if (error != null) {
    throw PlayersException(null, [
      error == 'access_denied'
          ? 'Signing in with Google was cancelled.'
          : 'Google said: $error.',
    ]);
  }
  final token = answer['id_token'];
  if (token == null || token.isEmpty) {
    throw const PlayersException(null, ['Google sent back no sign-in.']);
  }
  if (nonceOf(token) != nonce) {
    throw const PlayersException(null, [
      'That Google sign-in wasn’t made for this game. Sign in again.',
    ]);
  }
  return token;
}
