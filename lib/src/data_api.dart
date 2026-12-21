/// The data API (`/v1/{game}/…` on the data function's URL), which the
/// cloud data, names, leaderboards and sync classes call with the player's
/// access token (docs/design/cloud-data-leaderboards.md, "The data API").
library;

import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:http/http.dart' as http;

import 'address.dart';
import 'app_identity.dart';
import 'just_cloud_auth.dart';
import 'options.dart';
import 'players_api.dart';

/// Why a data call didn't work. A [PlayersException], so one `catch` takes
/// both: the status is 400 for something the server won't take, 401 for a
/// sign-in that's over (sign in again), 403 when the game has no player
/// accounts, the service is off, or the build has no API key the game
/// takes (`api-key-invalid`), 404 for no such board, player or file,
/// 409 for a conflict, 413 for too much data, 429 for a limit (its message
/// says how long to wait), 503 when the service stayed busy, 507 when the
/// project's player files (or community games) are full, and null when it
/// couldn't be reached.
/// [code] tells apart refusals with the same status. The storage and analytics clients check names,
/// paths and sizes before calling, with the server's rules, and refuse
/// with the status the server would give (400, or 413 for a size); so do
/// the community and comments clients, with 404 for an ID that can't be
/// one.
class DataException extends PlayersException {
  const DataException(
    super.status,
    super.errors, {
    super.code,
    this.versions = const {},
    this.rev,
  });

  /// For a 409 from a change made `ifVersion`: the keys' versions now (0 for
  /// a key that isn't there). Read them again, then change them.
  final Map<String, int> versions;

  /// For a 409 from a community game's update made from an old revision:
  /// its revision now. Load it again, then change it.
  final int? rev;
}

/// Calls the data API for [auth]'s game, as its signed-in player, with
/// [auth]'s API key. A token the API refuses (401, `token-outdated` among
/// them) is renewed once, and so is one refused as `account-required` (403)
/// when the player here has an account: a token from before they linked
/// it. A busy service (503) is tried again a few times, a second or more
/// apart. Any other refusal, an API key's 403 included, comes back as it is.
class DataApi {
  /// [apiUrl] defaults to `JustCloud.initialize`'s options, then
  /// `JUST_CLOUD_DATA_API`. [wait] stands in for the pause between tries,
  /// in tests.
  DataApi(
    this.auth, {
    String? apiUrl,
    http.Client? client,
    Future<void> Function(Duration)? wait,
  }) : apiUrl = apiUrl ?? defaultDataApi(),
       _client = client,
       _ownsClient = client == null,
       _wait = wait ?? Future<void>.delayed;

  final JustCloudAuth auth;
  final String apiUrl;
  final bool _ownsClient;
  final Future<void> Function(Duration) _wait;
  http.Client? _client;

  /// The most tries a busy service gets.
  static const tries = 3;

  String get game => auth.game;

  Uri get _base {
    if (apiUrl.isEmpty) {
      throw StateError(
        'The data API has no address: give an apiUrl, or build with '
        '--dart-define=JUST_CLOUD_DATA_API=<url>.',
      );
    }
    final base = apiAddress(apiUrl, 'The data API');
    return base.path.endsWith('/') ? base : base.replace(path: '${base.path}/');
  }

  /// [method] on `v1/{game}/{path}`, with [query] and a JSON [body]: the
  /// answer's JSON object. Throws [DataException], or the
  /// [PlayersException] of a sign-in that couldn't be renewed. With
  /// [retryBusy] false, a 503 comes back at once, for a call that mustn't
  /// be sent twice in a row (a store purchase).
  Future<Map<String, Object?>> call(
    String method,
    String path, {
    Map<String, String>? query,
    Object? body,
    bool retryBusy = true,
  }) async {
    final url = _base
        .resolve('v1/${Uri.encodeComponent(game)}/$path')
        .replace(
          queryParameters: query == null || query.isEmpty ? null : query,
        );
    var (renew, renewed) = (false, false);
    for (var attempt = 1; ; attempt++) {
      final token = await auth.accessToken(renew: renew);
      renew = false;
      final response = await _send(method, url, token, body);
      if (!renewed && _renewable(response)) {
        // Refused: renewed once, then tried again.
        renew = renewed = true;
        attempt--;
        continue;
      }
      final pause = retryBusy ? _retryAfter(response) : null;
      if (pause != null && attempt < tries) {
        await _wait(pause * attempt);
        continue;
      }
      return _answer(response);
    }
  }

  /// Sends [request] (made afresh for each try) to an address a call gave:
  /// a signed upload to the file storage, or a signed download from it.
  /// Those carry their own signature, not the player's token, nor the API
  /// key: they're the file storage's addresses, not the API's. A busy
  /// storage (500 or 503) is tried again a few times, a second or more
  /// apart; any other answer comes back as it is. Throws [DataException]
  /// when the storage can't be reached within [timeout]. An answer longer
  /// than [maxBytes] throws [tooLong] (by default [tooBig]'s), before more
  /// than that is kept.
  Future<http.Response> send(
    http.BaseRequest Function() request, {
    Duration timeout = const Duration(seconds: 20),
    int? maxBytes,
    DataException Function()? tooLong,
  }) async {
    for (var attempt = 1; ; attempt++) {
      final http.Response response;
      try {
        response = await Future(() async {
          final client = _client ??= http.Client();
          final streamed = await client.send(request());
          return maxBytes == null
              ? http.Response.fromStream(streamed)
              : limitedResponse(
                  streamed,
                  maxBytes,
                  tooLong ?? () => tooBig(maxBytes),
                );
        }).timeout(timeout);
      } on DataException {
        rethrow;
      } on Exception {
        throw const DataException(null, [
          'Couldn’t reach the file storage. Check the connection and try again.',
        ]);
      }
      final status = response.statusCode;
      if ((status == 500 || status == 503) && attempt < tries) {
        await _wait(Duration(seconds: attempt));
        continue;
      }
      return response;
    }
  }

  /// Lets go of the HTTP client it made.
  void close() {
    if (_ownsClient) {
      _client?.close();
      _client = null;
    }
  }

  Future<http.Response> _send(
    String method,
    Uri url,
    String token,
    Object? body,
  ) async {
    final request = http.Request(method, url)
      ..headers.addAll(await keyHeaders(auth.apiKey))
      ..headers['authorization'] = 'Bearer $token';
    if (body != null) {
      request.headers['content-type'] = 'application/json';
      request.body = jsonEncode(body);
    }
    try {
      return await http.Response.fromStream(
        await (_client ??= http.Client())
            .send(request)
            .timeout(const Duration(seconds: 20)),
      );
    } on Exception {
      throw const DataException(null, [
        'Couldn’t reach Just Cloud Services. Check the connection and try again.',
      ]);
    }
  }

  /// Whether a new access token may change [response]: a 401 (a token
  /// that's run out, or from before community games), or a 403
  /// `account-required` while the player here has an account, whose token
  /// is from before they linked it.
  bool _renewable(http.Response response) {
    if (response.statusCode == 401) return true;
    final player = auth.player.value;
    if (response.statusCode != 403 || player == null || player.isAnonymous) {
      return false;
    }
    try {
      final json = jsonDecode(utf8.decode(response.bodyBytes));
      return json is Map<String, Object?> && codeOf(json) == 'account-required';
    } on FormatException {
      return false;
    }
  }

  /// How long to wait before trying again, for a busy service (503); null
  /// for an answer to take as it is. A 429 is a limit, never tried again:
  /// its message says how long to wait.
  static Duration? _retryAfter(http.Response response) {
    if (response.statusCode != 503) return null;
    final seconds = int.tryParse(response.headers['retry-after'] ?? '');
    return Duration(seconds: (seconds ?? 1).clamp(1, 5));
  }

  static Map<String, Object?> _answer(http.Response response) {
    Object? json;
    try {
      json = jsonDecode(utf8.decode(response.bodyBytes));
    } on FormatException {
      json = null;
    }
    final status = response.statusCode;
    if (status >= 200 && status < 300) {
      if (json is Map<String, Object?>) return json;
      throw DataException(status, const [
        'The server sent back an answer this game can’t read.',
      ]);
    }
    final map = json is Map<String, Object?> ? json : const <String, Object?>{};
    final errors = map['errors'];
    final versions = map['versions'];
    final rev = map['rev'];
    throw DataException(
      status,
      errors is List && errors.isNotEmpty
          ? [for (final e in errors) '$e']
          : ['Just Cloud Services said $status. Try again.'],
      code: codeOf(map),
      versions: {
        if (versions is Map)
          for (final MapEntry(:key, :value) in versions.entries)
            if (value is num) '$key': value.toInt(),
      },
      rev: rev is num ? rev.toInt() : null,
    );
  }
}

/// [response] with its body, read as it arrives: one that says it's longer
/// than [maxBytes], or turns out to be, throws [tooLong] without being kept
/// whole.
Future<http.Response> limitedResponse(
  http.StreamedResponse response,
  int maxBytes,
  Exception Function() tooLong,
) async {
  final length = response.contentLength;
  if (length != null && length > maxBytes) {
    unawaited(response.stream.listen(null).cancel());
    throw tooLong();
  }
  final body = BytesBuilder(copy: false);
  // Leaving the loop by a throw stops the download.
  await for (final chunk in response.stream) {
    body.add(chunk);
    if (body.length > maxBytes) throw tooLong();
  }
  return http.Response.bytes(
    body.takeBytes(),
    response.statusCode,
    request: response.request,
    headers: response.headers,
    isRedirect: response.isRedirect,
    persistentConnection: response.persistentConnection,
    reasonPhrase: response.reasonPhrase,
  );
}

/// A download refused (413) for being longer than [maxBytes].
DataException tooBig(int maxBytes) => DataException(413, [
  'The file is bigger than the ${sizeText(maxBytes)} this game takes.',
]);

/// [bytes] as a person reads it: bytes under a KB, KB under a megabyte,
/// MB from there.
String sizeText(int bytes) => bytes < 1024
    ? '$bytes bytes'
    : bytes < 1024 * 1024
    ? '${(bytes / 1024).ceil()} KB'
    : '${(bytes / (1024 * 1024)).toStringAsFixed(1)} MB';

/// [json]'s field [name] as a string, or [fallback].
String stringOf(
  Map<String, Object?> json,
  String name, [
  String fallback = '',
]) => json[name] is String ? json[name] as String : fallback;

/// [json]'s field [name] as a whole number, or [fallback].
int intOf(Map<String, Object?> json, String name, [int fallback = 0]) =>
    json[name] is num ? (json[name] as num).toInt() : fallback;

/// [json]'s field [name] as a list of objects.
List<Map<String, Object?>> listOf(Map<String, Object?> json, String name) => [
  if (json[name] case final List list)
    for (final item in list)
      if (item is Map<String, Object?>) item,
];

/// [json]'s field [name] as an object, or an empty one.
Map<String, Object?> objectOf(Map<String, Object?> json, String name) =>
    json[name] is Map<String, Object?>
    ? json[name] as Map<String, Object?>
    : const {};

/// [json]'s field [name] as a time, or null.
DateTime? timeOf(Map<String, Object?> json, String name) =>
    json[name] is String ? DateTime.tryParse(json[name] as String) : null;
