import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:url_launcher/url_launcher.dart';

import '../config.dart';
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
  }) : _open = open ?? _launch,
       _close = close ?? _closeInApp,
       _inApp = inApp ?? (Platform.isAndroid || Platform.isIOS);

  final String game;
  final String clientId;
  final int port;
  final String returnUrl;
  final Duration timeout;
  final Future<bool> Function(Uri url, {required bool inApp}) _open;
  final Future<void> Function() _close;
  final bool _inApp;

  /// Where the return page sends the browser on to: [_serve].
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
    final HttpServer server;
    try {
      server = await HttpServer.bind(InternetAddress.loopbackIPv4, port);
    } on SocketException {
      throw PlayersException(null, [
        'Port $port is busy, so the Google sign-in has nowhere to come back '
            'to. Close whatever is using it and try again.',
      ]);
    }
    final state = Uri(
      queryParameters: {'g': game, 'local': local, 'r': randomHex(16)},
    ).query;
    final nonce = newNonce(game);
    final answer = Completer<String>();
    final serving = server.listen((req) => _serve(req, state, answer));
    try {
      final opened = await _open(
        googleSignInUrl(
          clientId: clientId,
          redirectUri: returnUrl,
          state: state,
          nonce: nonce,
        ),
        inApp: _inApp,
      );
      if (!opened) {
        throw const PlayersException(null, [
          'Couldn’t open a browser to sign in with Google.',
        ]);
      }
      final fragment = await answer.future.timeout(
        timeout,
        onTimeout: () => throw const PlayersException(null, [
          'Signing in with Google took too long. Try again.',
        ]),
      );
      final token = checkGoogleAnswer(
        Uri.splitQueryString(fragment),
        state: state,
        nonce: nonce,
      );
      return GoogleAnswer(idToken: token, nonce: nonce, intent: intent);
    } finally {
      await serving.cancel();
      await server.close(force: true);
      if (_inApp) await _close();
    }
  }

  /// GET / is where the return page sends the browser: its page posts the
  /// address's `#…` part (which never reaches a server by itself) to POST
  /// /done. Only an answer with this sign-in's [state] counts: anything else
  /// posted there is refused, and the game keeps waiting.
  Future<void> _serve(
    HttpRequest req,
    String state,
    Completer<String> answer,
  ) async {
    final res = req.response;
    res.headers
      ..set('cache-control', 'no-store')
      ..set('referrer-policy', 'no-referrer');
    if (req.method == 'GET' && req.uri.path == '/') {
      res.headers.contentType = ContentType.html;
      res.write(_page);
    } else if (req.method == 'POST' && req.uri.path == '/done') {
      res.statusCode = await _answered(req, state, answer);
    } else {
      res.statusCode = HttpStatus.notFound;
    }
    await res.close();
  }

  Future<int> _answered(
    HttpRequest req,
    String state,
    Completer<String> answer,
  ) async {
    // Its own page, or no browser at all: never another site's page.
    final origin = req.headers.value('origin');
    final fromHere = origin == null || origin == 'http://$local';
    final bytes = BytesBuilder(copy: false);
    var size = 0;
    await for (final chunk in req) {
      size += chunk.length;
      if (size <= _maxAnswer) bytes.add(chunk);
    }
    if (!fromHere) return HttpStatus.forbidden;
    if (size > _maxAnswer) return HttpStatus.requestEntityTooLarge;
    final body = utf8.decode(bytes.takeBytes(), allowMalformed: true);
    final Map<String, String> fields;
    try {
      fields = Uri.splitQueryString(body);
    } on FormatException {
      return HttpStatus.badRequest;
    }
    if (fields['state'] != state) return HttpStatus.badRequest;
    if (!answer.isCompleted) answer.complete(body);
    return HttpStatus.noContent;
  }

  static Future<bool> _launch(Uri url, {required bool inApp}) => launchUrl(
    url,
    mode: inApp ? LaunchMode.inAppBrowserView : LaunchMode.externalApplication,
  );

  static Future<void> _closeInApp() async {
    if (await supportsCloseForLaunchMode(LaunchMode.inAppBrowserView)) {
      await closeInAppWebView();
    }
  }
}

/// Google's answer is an ID token, about 1 KB.
const _maxAnswer = 16 * 1024;

const _page = '''<!DOCTYPE html>
<html lang="en"><head><meta charset="utf-8">
<meta name="viewport" content="width=device-width, initial-scale=1">
<title>Signing in</title>
<style>body{font:16px/1.5 system-ui,sans-serif;margin:3rem auto;max-width:32rem;padding:0 1rem;background:#121212;color:#eee}</style>
</head><body><p id="m">Finishing signing in…</p>
<script>
const m = document.getElementById('m');
const answer = location.hash.slice(1);
history.replaceState(null, '', '/');
fetch('/done', { method: 'POST', body: answer })
  .then((r) => {
    m.textContent = r.ok
      ? 'Done. You can close this tab and go back to your game.'
      : 'This isn\u2019t the sign-in your game is waiting for. Sign in again from the game.';
  })
  .catch(() => { m.textContent = 'The game stopped waiting. Sign in again from it.'; });
</script></body></html>''';
