import 'dart:io';

import '../config.dart';
import '../loopback.dart';
import '../players_api.dart';
import 'google_android.dart';
import 'google_sign_in.dart';

export 'google_android.dart' show AndroidGoogleSignIn;

/// Android: Google's own account sheet, in the game
/// ([AndroidGoogleSignIn]).
///
/// iOS, macOS, Windows and Linux: [LoopbackGoogleSignIn]. Google's page
/// opens in the browser (in the game on iOS), and sends the browser to Just
/// Cloud Services' return page. That page asks the player whether they're
/// signing in to this game, and if so sends the browser on to a page the
/// game serves on 127.0.0.1 while it waits, which hands the token over.
GoogleSignIn createGoogleSignIn({
  required String game,
  required String clientId,
  bool? android,
}) => (android ?? Platform.isAndroid)
    ? AndroidGoogleSignIn(game: game, clientId: clientId)
    : LoopbackGoogleSignIn(game: game, clientId: clientId);

class LoopbackGoogleSignIn implements GoogleSignIn {
  LoopbackGoogleSignIn({
    required this.game,
    required this.clientId,
    this.port = googleLoopbackPort,
    this.returnUrl = googleReturnUrl,
    this.timeout = const Duration(minutes: 5),
    Future<bool> Function(Uri url, {required bool inApp})? open,
    Future<void> Function()? close,
    bool? inApp,
  }) : _open = open ?? launchSignIn,
       _close = close ?? closeSignIn,
       _inApp = inApp ?? (Platform.isAndroid || Platform.isIOS);

  final String game;
  final String clientId;
  final int port;
  final String returnUrl;
  final Duration timeout;
  final Future<bool> Function(Uri url, {required bool inApp}) _open;
  final Future<void> Function() _close;
  final bool _inApp;

  /// Where the return page sends the browser on to: [loopbackAnswer]'s
  /// page.
  String get local => '127.0.0.1:$port';

  @override
  Future<GoogleAnswer?> returned() async => null;

  @override
  Future<GoogleAnswer> start(GoogleIntent intent) async {
    if (clientId.isEmpty) {
      throw const PlayersException(null, [
        'Google sign-in isn’t set up for this game yet.',
      ]);
    }
    final state = Uri(
      queryParameters: {'g': game, 'local': local, 'r': randomHex(16)},
    ).query;
    final nonce = newNonce(game);
    final fragment = await loopbackAnswer(
      provider: 'Google',
      port: port,
      url: googleSignInUrl(
        clientId: clientId,
        redirectUri: returnUrl,
        state: state,
        nonce: nonce,
      ),
      state: state,
      timeout: timeout,
      inApp: _inApp,
      open: _open,
      close: _close,
    );
    final token = checkGoogleAnswer(
      Uri.splitQueryString(fragment),
      state: state,
      nonce: nonce,
    );
    return GoogleAnswer(idToken: token, nonce: nonce, intent: intent);
  }
}
