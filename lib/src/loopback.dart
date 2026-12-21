/// The page a native game serves on 127.0.0.1 while a sign-in runs in a
/// browser: Google's or Apple's. Not for the web.
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:url_launcher/url_launcher.dart';

import 'players_api.dart';

/// Opens [url] in a browser, and serves 127.0.0.1:[port] until Just Cloud
/// Services' return page sends the browser back there with the answer:
/// the address's `#…` part (which never reaches a server by itself),
/// posted by the page this serves. Only an answer with [state] counts:
/// anything else posted there is refused, and the game keeps waiting.
/// [provider] names the sign-in in the errors: "Google", "Apple".
Future<String> loopbackAnswer({
  required String provider,
  required int port,
  required Uri url,
  required String state,
  required Duration timeout,
  required bool inApp,
  Future<bool> Function(Uri url, {required bool inApp}) open = launchSignIn,
  Future<void> Function() close = closeSignIn,
}) async {
  final HttpServer server;
  try {
    server = await HttpServer.bind(InternetAddress.loopbackIPv4, port);
  } on SocketException {
    throw PlayersException(null, [
      'Port $port is busy, so the $provider sign-in has nowhere to come back '
          'to. Close whatever is using it and try again.',
    ]);
  }
  final local = '127.0.0.1:$port';
  final answer = Completer<String>();
  final serving = server.listen((req) => _serve(req, local, state, answer));
  try {
    final opened = await open(url, inApp: inApp);
    if (!opened) {
      throw PlayersException(null, [
        'Couldn’t open a browser to sign in with $provider.',
      ]);
    }
    return await answer.future.timeout(
      timeout,
      onTimeout: () => throw PlayersException(null, [
        'Signing in with $provider took too long. Try again.',
      ]),
    );
  } finally {
    await serving.cancel();
    await server.close(force: true);
    if (inApp) await close();
  }
}

/// GET / is where the return page sends the browser: its page posts the
/// answer to POST /done.
Future<void> _serve(
  HttpRequest req,
  String local,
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
    res.statusCode = await _answered(req, local, state, answer);
  } else {
    res.statusCode = HttpStatus.notFound;
  }
  await res.close();
}

Future<int> _answered(
  HttpRequest req,
  String local,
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

/// Opens a sign-in page: in the game on phones, in the browser elsewhere.
Future<bool> launchSignIn(Uri url, {required bool inApp}) => launchUrl(
  url,
  mode: inApp ? LaunchMode.inAppBrowserView : LaunchMode.externalApplication,
);

/// Closes the in-game browser a sign-in opened, where there's one.
Future<void> closeSignIn() async {
  if (await supportsCloseForLaunchMode(LaunchMode.inAppBrowserView)) {
    await closeInAppWebView();
  }
}

/// An answer is an ID token and a code, a few KB at most.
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
