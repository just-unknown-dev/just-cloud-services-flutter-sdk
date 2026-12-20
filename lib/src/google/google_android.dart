import 'package:google_sign_in_platform_interface/google_sign_in_platform_interface.dart';

import '../players_api.dart';
import 'google_sign_in.dart';

/// Android: Google's own account sheet, in the game (Credential Manager,
/// through flutter.dev's `google_sign_in_android`). The game never leaves
/// the front, so Android neither freezes it nor cuts its network, as it does
/// to a game waiting behind a browser.
///
/// The ID token is for the players' web client ([clientId], its `aud`),
/// asked for by the game's Android OAuth client (its `azp`): one per signing
/// key, in the same Google Cloud project, for the game's package name.
///
/// [platform] gives the Google sign-in to use; by default
/// `GoogleSignInPlatform.instance`, which Flutter sets to
/// `google_sign_in_android`'s on Android. (This file imports only the
/// platform interface: importing the Android package would make the whole
/// SDK Android-only to pub.dev.) Each sign-in first gives it the players'
/// client ID and a new nonce, since the players API takes each nonce once,
/// and sign-ins run one at a time. A game that uses `google_sign_in` itself
/// shares that instance: give this class its own instead, with
/// `platform: GoogleSignInAndroid.new`.
class AndroidGoogleSignIn implements GoogleSignIn {
  AndroidGoogleSignIn({
    required this.game,
    required this.clientId,
    GoogleSignInPlatform Function()? platform,
  }) : _platform = platform ?? _shared;

  final String game;
  final String clientId;
  final GoogleSignInPlatform Function() _platform;

  static GoogleSignInPlatform _shared() => GoogleSignInPlatform.instance;

  /// The sign-in running now: the next one waits for it.
  static Future<void> _running = Future.value();

  @override
  Future<GoogleAnswer?> returned() async => null;

  @override
  Future<GoogleAnswer> start(GoogleIntent intent) {
    final run = _running.then((_) => _start(intent));
    _running = run.then((_) {}, onError: (_) {});
    return run;
  }

  Future<GoogleAnswer> _start(GoogleIntent intent) async {
    if (clientId.isEmpty) {
      throw const PlayersException(null, [
        'Google sign-in isn’t set up for this game yet.',
      ]);
    }
    final nonce = newNonce(game);
    final AuthenticationResults results;
    try {
      final google = _platform();
      await google.init(InitParameters(serverClientId: clientId, nonce: nonce));
      results = await google.authenticate(const AuthenticateParameters());
    } on GoogleSignInException catch (e) {
      throw PlayersException(null, [_problem(e)]);
    } on UnimplementedError {
      throw const PlayersException(null, [
        'Google sign-in isn’t in this build of the game.',
      ]);
    }
    final token = results.authenticationTokens.idToken;
    if (token == null || token.isEmpty) {
      throw const PlayersException(null, ['Google sent back no sign-in.']);
    }
    if (nonceOf(token) != nonce) {
      throw const PlayersException(null, [
        'That Google sign-in wasn’t made for this game. Sign in again.',
      ]);
    }
    return GoogleAnswer(idToken: token, nonce: nonce, intent: intent);
  }

  static String _problem(GoogleSignInException e) {
    final said = e.description?.trim() ?? '';
    if (_notSetUp(e.code, said)) return _setUp;
    return switch (e.code) {
      GoogleSignInExceptionCode.canceled =>
        'Signing in with Google was cancelled.',
      GoogleSignInExceptionCode.interrupted =>
        'Signing in with Google was interrupted. Try again.',
      GoogleSignInExceptionCode.uiUnavailable =>
        'Google’s sign-in couldn’t open just now. Try again.',
      _ =>
        'Signing in with Google didn’t work'
            '${said.isEmpty || said.length > 200 ? '' : ' ($said)'}. '
            'Try again.',
    };
  }

  /// Google's answers when the game's Android OAuth client is missing or
  /// wrong: "[28444] Developer console is not set up correctly", or no
  /// credential at all, which is how a missing client usually shows.
  static bool _notSetUp(GoogleSignInExceptionCode code, String said) =>
      code == GoogleSignInExceptionCode.clientConfigurationError ||
      code == GoogleSignInExceptionCode.providerConfigurationError ||
      said.contains('28444') ||
      said.toLowerCase().contains('developer console') ||
      said.startsWith('No credential available');

  static const _setUp =
      'Google sign-in isn’t set up for this app on Android: it needs an '
      'Android OAuth client for its package name and signing key, in the '
      'same Google Cloud project as the players’ client. Or this device has '
      'no Google Play services.';
}
