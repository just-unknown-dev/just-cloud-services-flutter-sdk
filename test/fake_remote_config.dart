import 'dart:convert';

import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

/// Remote config in memory, for one game, as the data function answers
/// `GET /v1/{game}/config`: the values the dashboard set, to the app's API
/// key alone, with no player. Anything else is a 404.
class FakeRemoteConfig {
  FakeRemoteConfig({this.game = 'dustline'});

  final String game;

  /// The values the dashboard set, their version (0 while none are set) and
  /// when they were set (null while none are).
  var values = <String, Object?>{};
  var version = 0;
  String? updated;

  /// While set, a call without one of these API keys is a 403
  /// `api-key-invalid`, as when the project requires keys.
  Set<String>? keys;

  /// "METHOD path", call by call: `GET /v1/dustline/config`.
  final calls = <String>[];

  /// Each call's headers, in the order of [calls].
  final headers = <Map<String, String>>[];

  /// The next calls are refused with these statuses and codes, in turn. A
  /// 503 says to try again after a second.
  final refuseNext = <(int, String?)>[];

  /// The words of each refusal.
  static const refusal = 'Refused for the test.';

  /// While set, it can't be reached: each call fails as a lost connection
  /// does.
  var unreachable = false;

  /// While set, a call is answered 200 with this body instead.
  String? answerWith;

  late final client = MockClient(_answer);

  /// Sets [values] as the dashboard does, as a new version. (The real one
  /// keeps the version for the same values; this one doesn't, so tests can
  /// fetch a new version that changes nothing.)
  void set(
    Map<String, Object?> values, {
    String updated = '2026-12-20T10:00:00.000Z',
  }) {
    this.values = values;
    version++;
    this.updated = updated;
  }

  Future<http.Response> _answer(http.Request req) async {
    calls.add('${req.method} ${req.url.path}');
    headers.add(Map.of(req.headers));
    if (unreachable) throw http.ClientException('offline', req.url);
    if (refuseNext.isNotEmpty) {
      final (status, code) = refuseNext.removeAt(0);
      return _error(
        status,
        refusal,
        code: code,
        headers: {if (status == 503) 'retry-after': '1'},
      );
    }
    if (keys case final keys? when !keys.contains(req.headers['x-just-key'])) {
      return _error(
        403,
        "That API key isn't one of $game's: download the project's config "
        'again.',
        code: 'api-key-invalid',
      );
    }
    if (req.method != 'GET' || !req.url.path.endsWith('/v1/$game/config')) {
      return _error(404, 'There is no ${req.method} ${req.url.path}.');
    }
    if (answerWith case final body?) {
      return http.Response(
        body,
        200,
        headers: {'content-type': 'application/json'},
      );
    }
    return http.Response(
      jsonEncode({'values': values, 'version': version, 'updated': updated}),
      200,
      headers: {
        'content-type': 'application/json',
        'cache-control': 'public, s-maxage=60',
      },
    );
  }

  http.Response _error(
    int status,
    String message, {
    String? code,
    Map<String, String> headers = const {},
  }) => http.Response(
    jsonEncode({
      'errors': [message],
      'code': ?code,
    }),
    status,
    headers: {
      'content-type': 'application/json',
      'cache-control': 'no-store',
      ...headers,
    },
  );
}
