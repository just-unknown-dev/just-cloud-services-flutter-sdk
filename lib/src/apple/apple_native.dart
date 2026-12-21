import 'dart:io';

import 'package:flutter/services.dart' show MissingPluginException;
import 'package:sign_in_with_apple_platform_interface/sign_in_with_apple_platform_interface.dart';

import '../config.dart';
import '../google/google_sign_in.dart' show nonceOf;
import '../loopback.dart';
import '../players_api.dart';
import 'apple_sign_in.dart';

/// iOS and macOS: Apple's own sheet ([NativeAppleSignIn]), for the app's
/// bundle ID.
///
/// Android, Windows and Linux: [LoopbackAppleSignIn]. Apple's page opens in
/// the browser (in the game on Android), with the game's Services ID, and
/// sends the browser to Just Cloud Services' return page. That page asks the
/// player whether they're signing in to this game, and if so sends the
/// browser on to a page the game serves on 127.0.0.1 while it waits, which
/// hands the token over: as for Google.
AppleSignIn createAppleSignIn({
  required String game,
  required String servicesId,
  bool? native,
}) => (native ?? (Platform.isIOS || Platform.isMacOS))
    ? NativeAppleSignIn(game: game)
    : LoopbackAppleSignIn(game: game, servicesId: servicesId);

/// Apple's own sheet, through the sign_in_with_apple plugin, which the SDK
/// brings: the token is for the app's bundle ID, which the project's iOS or
/// macOS app has (Settings › Apps & keys).
class NativeAppleSignIn implements AppleSignIn {
  NativeAppleSignIn({required this.game, SignInWithApplePlatform? platform})
    : _platform = platform;

  final String game;
  final SignInWithApplePlatform? _platform;

  @override
  Future<AppleAnswer?> returned() async => null;

  @override
  Future<AppleAnswer> start(AppleIntent intent) async {
    final nonce = newAppleNonce(game);
    final AuthorizationCredentialAppleID credential;
    try {
      credential = await (_platform ?? SignInWithApplePlatform.instance)
          .getAppleIDCredential(scopes: const [], nonce: hashNonce(nonce));
    } on SignInWithAppleAuthorizationException catch (e) {
      throw PlayersException(null, [
        e.code == AuthorizationErrorCode.canceled
            ? 'Signing in with Apple was cancelled.'
            : 'Apple said: ${e.message}',
      ]);
    } on SignInWithAppleNotSupportedException {
      throw const PlayersException(null, [
        'Sign in with Apple isn’t available on this device.',
      ]);
    } on MissingPluginException {
      throw const PlayersException(null, [
        'Sign in with Apple isn’t in this build: rebuild the game.',
      ]);
    } on SignInWithAppleException catch (e) {
      throw PlayersException(null, ['Apple said: $e']);
    }
    final token = credential.identityToken;
    if (token == null || token.isEmpty) {
      throw const PlayersException(null, ['Apple sent back no sign-in.']);
    }
    if (nonceOf(token) != hashNonce(nonce)) {
      throw const PlayersException(null, [
        'That Apple sign-in wasn’t made for this game. Sign in again.',
      ]);
    }
    final code = credential.authorizationCode;
    return AppleAnswer(
      idToken: token,
      nonce: nonce,
      code: code.isEmpty ? null : code,
      intent: intent,
    );
  }
}

/// Apple's page in a browser, answering through Just Cloud Services' return
/// page to the game waiting on 127.0.0.1 ([appleLoopbackPort]).
class LoopbackAppleSignIn implements AppleSignIn {
  LoopbackAppleSignIn({
    required this.game,
    required this.servicesId,
    this.port = appleLoopbackPort,
    this.returnUrl = appleReturnUrl,
    this.timeout = const Duration(minutes: 5),
    Future<bool> Function(Uri url, {required bool inApp})? open,
    Future<void> Function()? close,
    bool? inApp,
  }) : _open = open ?? launchSignIn,
       _close = close ?? closeSignIn,
       _inApp = inApp ?? Platform.isAndroid;

  final String game;

  /// The game's Services ID, from its config (`appleServicesId`).
  final String servicesId;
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
  Future<AppleAnswer?> returned() async => null;

  @override
  Future<AppleAnswer> start(AppleIntent intent) async {
    if (servicesId.isEmpty) {
      throw const PlayersException(null, [
        'Sign in with Apple isn’t set up for this game yet: it needs a '
            'Services ID (Player accounts › Sign-in methods), and the config '
            'downloaded again.',
      ]);
    }
    final nonce = newAppleNonce(game);
    final state = appleState(game, nonce, local: local);
    final fragment = await loopbackAnswer(
      provider: 'Apple',
      port: port,
      url: appleSignInUrl(
        servicesId: servicesId,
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
    return checkAppleAnswer(
      Uri.splitQueryString(fragment),
      state: state,
      nonce: nonce,
      intent: intent,
    );
  }
}
