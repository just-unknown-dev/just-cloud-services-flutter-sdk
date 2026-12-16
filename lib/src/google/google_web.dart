import 'dart:async';
import 'dart:convert';

import 'package:web/web.dart' as web;

import '../config.dart';
import '../players_api.dart';
import 'google_sign_in.dart';

/// The web: the whole page goes to Google's, which sends it to Just Cloud
/// Services' return page, which sends it back to the game's own site with
/// the token after `#`. (Games send `Cross-Origin-Opener-Policy:
/// same-origin`, so a popup couldn't hand the token back.)
GoogleSignIn createGoogleSignIn({
  required String game,
  required String clientId,
}) => RedirectGoogleSignIn(game: game, clientId: clientId);

class RedirectGoogleSignIn implements GoogleSignIn {
  RedirectGoogleSignIn({
    required this.game,
    required this.clientId,
    this.returnUrl = googleReturnUrl,
  });

  final String game;
  final String clientId;
  final String returnUrl;

  /// What the sign-in that left the page asked for, in this tab only.
  String get _key => 'just_cloud.$game.google';

  @override
  Future<GoogleAnswer?> returned() async {
    final hash = web.window.location.hash;
    if (hash.length < 2) return null;
    final answer = Uri.splitQueryString(hash.substring(1));
    if (answer['jcs'] != 'google') return null;
    // The token leaves the address straight away.
    final here = web.window.location;
    web.window.history.replaceState(null, '', '${here.pathname}${here.search}');
    final pending = web.window.sessionStorage.getItem(_key);
    web.window.sessionStorage.removeItem(_key);
    if (pending == null) {
      throw const PlayersException(null, [
        'That Google sign-in wasn’t started in this tab. Sign in again.',
      ]);
    }
    final asked = jsonDecode(pending) as Map<String, Object?>;
    final nonce = asked['nonce'] as String;
    final token = checkGoogleAnswer(
      answer,
      state: asked['state'] as String,
      nonce: nonce,
    );
    return GoogleAnswer(
      idToken: token,
      nonce: nonce,
      intent: GoogleIntent.values.byName(asked['intent'] as String),
    );
  }

  @override
  Future<GoogleAnswer> start(GoogleIntent intent) {
    if (clientId.isEmpty) {
      throw const PlayersException(null, [
        'Google sign-in isn’t set up for this game yet.',
      ]);
    }
    final location = web.window.location;
    final host = location.hostname;
    final local = host == 'localhost' || host == '127.0.0.1';
    final state = Uri(
      queryParameters: {
        'g': game,
        if (local)
          'local': '$host:${location.port.isEmpty ? '80' : location.port}',
        'r': randomHex(16),
      },
    ).query;
    final nonce = newNonce(game);
    web.window.sessionStorage.setItem(
      _key,
      jsonEncode({'state': state, 'nonce': nonce, 'intent': intent.name}),
    );
    web.window.location.assign(
      googleSignInUrl(
        clientId: clientId,
        redirectUri: returnUrl,
        state: state,
        nonce: nonce,
      ).toString(),
    );
    return Completer<GoogleAnswer>().future; // the page is leaving
  }
}
