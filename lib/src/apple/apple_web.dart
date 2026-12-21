import 'dart:async';
import 'dart:convert';

import 'package:web/web.dart' as web;

import '../config.dart';
import '../players_api.dart';
import 'apple_sign_in.dart';

/// The web: the whole page goes to Apple's, which sends it to Just Cloud
/// Services' return page, which checks the sign-in is this game's and sends
/// it back to the game's own site with the token after `#`. As Google's.
AppleSignIn createAppleSignIn({
  required String game,
  required String servicesId,
}) => RedirectAppleSignIn(game: game, servicesId: servicesId);

class RedirectAppleSignIn implements AppleSignIn {
  RedirectAppleSignIn({
    required this.game,
    required this.servicesId,
    this.returnUrl = appleReturnUrl,
  });

  final String game;
  final String servicesId;
  final String returnUrl;

  /// What the sign-in that left the page asked for, in this tab only.
  String get _key => 'just_cloud.$game.apple';

  @override
  Future<AppleAnswer?> returned() async {
    final hash = web.window.location.hash;
    if (hash.length < 2) return null;
    final answer = Uri.splitQueryString(hash.substring(1));
    if (answer['jcs'] != 'apple') return null;
    // The token and code leave the address straight away.
    final here = web.window.location;
    web.window.history.replaceState(null, '', '${here.pathname}${here.search}');
    final pending = web.window.sessionStorage.getItem(_key);
    web.window.sessionStorage.removeItem(_key);
    if (pending == null) {
      throw const PlayersException(null, [
        'That Apple sign-in wasn’t started in this tab. Sign in again.',
      ]);
    }
    final asked = jsonDecode(pending) as Map<String, Object?>;
    return checkAppleAnswer(
      answer,
      state: asked['state'] as String,
      nonce: asked['nonce'] as String,
      intent: AppleIntent.values.byName(asked['intent'] as String),
    );
  }

  @override
  Future<AppleAnswer> start(AppleIntent intent) {
    if (servicesId.isEmpty) {
      throw const PlayersException(null, [
        'Sign in with Apple isn’t set up for this game yet: it needs a '
            'Services ID (Player accounts › Sign-in methods), and the config '
            'downloaded again.',
      ]);
    }
    final location = web.window.location;
    final host = location.hostname;
    final local = host == 'localhost' || host == '127.0.0.1';
    final nonce = newAppleNonce(game);
    final state = appleState(
      game,
      nonce,
      local: local
          ? '$host:${location.port.isEmpty ? '80' : location.port}'
          : null,
    );
    web.window.sessionStorage.setItem(
      _key,
      jsonEncode({'state': state, 'nonce': nonce, 'intent': intent.name}),
    );
    web.window.location.assign(
      appleSignInUrl(
        servicesId: servicesId,
        redirectUri: returnUrl,
        state: state,
        nonce: nonce,
      ).toString(),
    );
    return Completer<AppleAnswer>().future; // the page is leaving
  }
}
