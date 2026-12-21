/// The players API (`/v1/{game}/…`), call by call.
library;

import 'dart:async';
import 'dart:convert';

import 'package:http/http.dart' as http;

import 'address.dart';
import 'app_identity.dart';

/// How a player signs in. An email (Just Cloud Services 1.4.0) isn't one of
/// its own: it belongs to a username, and signs in with its password.
enum SignInMethod { anonymous, google, username, apple }

/// A player of one game.
class Player {
  const Player({
    required this.id,
    required this.methods,
    this.created,
    this.username,
    this.email,
  });

  /// [json] as the API sends it: `{id, created, methods, username?,
  /// email?}`.
  factory Player.fromJson(Map<String, Object?> json) {
    final id = json['id'];
    if (id is! String || id.isEmpty) {
      throw const PlayersException(null, [
        'The server sent a player with no ID.',
      ]);
    }
    final methods = json['methods'];
    return Player(
      id: id,
      created: json['created'] is String
          ? DateTime.tryParse(json['created'] as String)
          : null,
      methods: [
        if (methods is List)
          for (final m in methods)
            ...SignInMethod.values.where((v) => v.name == m),
      ],
      username: json['username'] as String?,
      email: json['email'] is String ? json['email'] as String : null,
    );
  }

  /// 26 characters, lowercase letters and digits: the same in every session
  /// and on every device the player signs in on.
  final String id;

  /// When the player was made.
  final DateTime? created;

  /// How they sign in. An anonymous player has only
  /// [SignInMethod.anonymous]; linking Google or a username replaces it.
  final List<SignInMethod> methods;

  /// Their username, if they have one.
  final String? username;

  /// Their confirmed email, if they added one to their username
  /// ([JustCloudAuth.addEmail]): they sign in with it too, and reset a
  /// forgotten password with it. Only the player is sent it.
  final String? email;

  /// Whether the player has no other way in than the session kept on this
  /// device.
  bool get isAnonymous =>
      methods.isEmpty ||
      (methods.length == 1 && methods.first == SignInMethod.anonymous);

  /// "Player" and the first 6 characters of [id] in capitals ("Player
  /// ABC234"): the name leaderboards show until the player chooses one.
  /// Never their [username], which is half of how they sign in; for the name
  /// they chose, read `JustCloudNames.name`.
  String get defaultName =>
      // The data API's default name (its names.ts, defaultName).
      'Player ${id.substring(0, 6).toUpperCase()}';
}

/// Where a file of a player's data is up to. [none] is also one of more than
/// 24 hours ago: it's gone, and another can be asked for.
enum DataExportState { none, making, ready, failed }

/// A file of everything the game keeps about its player (Just Cloud Services
/// 1.4.0): their account, data, scores, achievements, wallet, comments,
/// friends and a list of their files, as JSON.
class DataExport {
  const DataExport({
    required this.state,
    this.asked,
    this.bytes,
    this.until,
    this.url,
  });

  /// [json] as the API sends it: `{state, asked, bytes, until, url}`.
  factory DataExport.fromJson(Map<String, Object?> json) {
    DateTime? time(Object? value) =>
        value is String ? DateTime.tryParse(value) : null;
    final state = DataExportState.values.asNameMap()[json['state']];
    if (state == null) {
      throw const PlayersException(null, [
        'The server sent back no data export.',
      ]);
    }
    final bytes = json['bytes'];
    final url = json['url'];
    return DataExport(
      state: state,
      asked: time(json['asked']),
      bytes: bytes is num ? bytes.toInt() : null,
      until: time(json['until']),
      url: url is String ? Uri.tryParse(url) : null,
    );
  }

  final DataExportState state;

  /// When it was asked for.
  final DateTime? asked;

  /// The file's size, once it's [DataExportState.ready].
  final int? bytes;

  /// When the file is deleted, 24 hours after it was asked for.
  final DateTime? until;

  /// Where to download the file, once it's [DataExportState.ready]: open it
  /// in the browser. It works for 10 minutes, for anyone who has it; ask
  /// again for a new one.
  final Uri? url;
}

/// The player a link answers with: from Just Cloud Services 1.2.0, with an
/// access token that says how they sign in now, so services that need an
/// account (publishing community games) take it at once. [accessToken] and
/// [expiresIn] are null from a server before 1.2.0.
class LinkedPlayer extends Player {
  const LinkedPlayer({
    required super.id,
    required super.methods,
    super.created,
    super.username,
    super.email,
    this.accessToken,
    this.expiresIn,
  });

  /// [json] as a link answers: `{player, accessToken?, expiresIn?}`.
  factory LinkedPlayer.fromJson(Map<String, Object?> json) {
    final player = json['player'];
    if (player is! Map<String, Object?>) {
      throw const PlayersException(null, ['The server sent back no player.']);
    }
    final p = Player.fromJson(player);
    final access = json['accessToken'];
    final expires = json['expiresIn'];
    final token = access is String && access.isNotEmpty && expires is num;
    return LinkedPlayer(
      id: p.id,
      methods: p.methods,
      created: p.created,
      username: p.username,
      email: p.email,
      accessToken: token ? access : null,
      expiresIn: token ? Duration(seconds: expires.toInt()) : null,
    );
  }

  /// An hour's proof of who the player is, with their new way of signing in.
  final String? accessToken;
  final Duration? expiresIn;

  /// The player alone, without the token.
  Player get player => Player(
    id: id,
    methods: methods,
    created: created,
    username: username,
    email: email,
  );
}

/// What signing in gives: the player, and their tokens.
class SignedIn {
  const SignedIn({
    required this.player,
    required this.accessToken,
    required this.expiresIn,
    required this.sessionToken,
  });

  factory SignedIn.fromJson(Map<String, Object?> json) {
    final player = json['player'];
    final access = json['accessToken'];
    final session = json['sessionToken'];
    final expires = json['expiresIn'];
    if (player is! Map<String, Object?> ||
        access is! String ||
        session is! String ||
        expires is! num) {
      throw const PlayersException(null, [
        'The server sent back a sign-in this game can’t read.',
      ]);
    }
    return SignedIn(
      player: Player.fromJson(player),
      accessToken: access,
      expiresIn: Duration(seconds: expires.toInt()),
      sessionToken: session,
    );
  }

  final Player player;

  /// For later services: an hour's proof of who the player is.
  final String accessToken;
  final Duration expiresIn;

  /// Kept on the device to sign in again without asking. Replaced each time
  /// it's used.
  final String sessionToken;
}

/// Why a call didn't work, in words a game can show its players.
class PlayersException implements Exception {
  const PlayersException(this.status, this.errors, {this.code});

  /// The HTTP status: 401 a sign-in that's over or wrong, 403 not allowed
  /// (player accounts off, or no API key the game takes), 409 taken, 429
  /// too many tries. Null when the server wasn't reached, or the answer came
  /// from Google or the device.
  final int? status;

  final List<String> errors;

  /// What the refusal is, for code to tell apart refusals with the same
  /// [status]: `accounts-off`, `service-off`, `api-key-invalid`,
  /// `player-deleted`, `too-many-requests`, `events-daily-limit`,
  /// `too-soon`, `sign-up-limit`, `locked`, `taken`, `banned`,
  /// `method-off` (403: a way of signing in the game hasn't turned on),
  /// `code-wrong` (an emailed code wrong, run out or tried too often),
  /// `email-limit` (429: too many emails to an address, or from the game),
  /// `board-closed`, `over-quota` or `project-files-full`; for
  /// community games, `token-outdated` (401), `account-required`,
  /// `publishing-banned` (403), `terms-required`, `text-refused` (400),
  /// `creator-limit` (409) or `community-full` (507); and for comments,
  /// `token-outdated`, `account-required` and `text-refused` too,
  /// `commenting-banned` (403), `comments-closed`, `thread-full`,
  /// `replies-full` or `comment-hidden` (409); for the economy,
  /// `not-enough`, `held-max`, `not-for-sale`, `not-consumable`,
  /// `purchase-pending` or `purchase-taken` (409), `earn-limit` (429),
  /// `purchase-refused` (400) or `store-off` (503); for push
  /// notifications, `too-soon` (429). Null for any
  /// other refusal, and when the SDK refused by itself. Unlike [errors], a
  /// code never changes.
  ///
  /// `api-key-invalid` (403) means the project requires API keys, and the
  /// build has none, another project's, or another app's: rebuild it with
  /// the config from the dashboard. It's never tried again by itself, and a
  /// session it refuses stays on the device.
  final String? code;

  String get message => errors.join(' ');

  @override
  String toString() => message;
}

/// Calls the players API for one [game]. A busy service (a 503 that says
/// when to try again) is tried again, up to [tries] times in all, a second
/// or more apart; except a Google or Apple sign-in or link, whose token
/// works once, and the calls whose tries are counted or that send an email:
/// a password change, an email added or confirmed, a reset.
class PlayersApi {
  /// [baseUrl] is the players function's URL: https, or http to this
  /// computer for testing (an [ArgumentError] otherwise). With [apiKey],
  /// every call sends it, with the app's package and certificate (Android)
  /// or bundle (iOS, macOS). [wait] stands in for the pause between tries,
  /// in tests.
  PlayersApi({
    required Uri baseUrl,
    required this.game,
    required this.client,
    this.apiKey,
    Future<void> Function(Duration)? wait,
  }) : baseUrl = baseUrl.path.endsWith('/')
           ? baseUrl
           : baseUrl.replace(path: '${baseUrl.path}/'),
       _wait = wait ?? Future<void>.delayed {
    if (!isSafeAddress(this.baseUrl)) {
      throw ArgumentError.value(
        '${this.baseUrl}',
        'baseUrl',
        'Not an https:// address: players\' passwords and tokens go only '
            'over https (http only to localhost, for testing)',
      );
    }
  }

  final Uri baseUrl;
  final String game;
  final http.Client client;

  /// The app's API key; null for none.
  final String? apiKey;
  final Future<void> Function(Duration) _wait;

  /// The most tries a busy service gets.
  static const tries = 3;

  Future<SignedIn> anonymous() => _signIn('anonymous');

  Future<SignedIn> google(String idToken, String nonce) =>
      _signIn('google', {'idToken': idToken, 'nonce': nonce}, true);

  /// Signs in with Apple's ID token, made with [nonce]'s SHA-256; [code],
  /// the sign-in's code, lets the players API revoke the account's tokens
  /// when the player is deleted.
  Future<SignedIn> apple(String idToken, String nonce, {String? code}) =>
      _signIn('apple', {
        'idToken': idToken,
        'nonce': nonce,
        'code': ?code,
      }, true);

  /// Signs in with a confirmed email and its username's password.
  Future<SignedIn> signInWithEmail(String email, String password) =>
      _signIn('email/sign-in', {'email': email, 'password': password});

  Future<SignedIn> signUpWithUsername(String username, String password) =>
      _signIn('username/sign-up', {'username': username, 'password': password});

  Future<SignedIn> signInWithUsername(String username, String password) =>
      _signIn('username/sign-in', {'username': username, 'password': password});

  /// A new access token, and a new session token in place of [sessionToken].
  Future<SignedIn> refresh(String sessionToken) =>
      _signIn('session', {'sessionToken': sessionToken});

  /// Ends [sessionToken]'s session; with [everywhere], every session of
  /// its player, on every device.
  Future<void> signOut(String sessionToken, {bool everywhere = false}) => _call(
    'POST',
    'sign-out',
    body: {'sessionToken': sessionToken, if (everywhere) 'everywhere': true},
  );

  Future<Player> me(String accessToken) async =>
      _player(await _call('GET', 'me', accessToken: accessToken));

  /// Adds a Google account to [accessToken]'s player: a [LinkedPlayer],
  /// with a new access token from a server that sends one.
  Future<Player> linkGoogle(
    String accessToken,
    String idToken,
    String nonce,
  ) async => LinkedPlayer.fromJson(
    await _call(
      'POST',
      'link/google',
      accessToken: accessToken,
      body: {'idToken': idToken, 'nonce': nonce},
      once: true,
    ),
  );

  /// Adds an Apple Account to [accessToken]'s player: a [LinkedPlayer], as
  /// [linkGoogle].
  Future<Player> linkApple(
    String accessToken,
    String idToken,
    String nonce, {
    String? code,
  }) async => LinkedPlayer.fromJson(
    await _call(
      'POST',
      'link/apple',
      accessToken: accessToken,
      body: {'idToken': idToken, 'nonce': nonce, 'code': ?code},
      once: true,
    ),
  );

  /// Sends a 6-digit code to [email], for [accessToken]'s player, who has a
  /// username and gives their [password]: whether it sent one (false: the
  /// email is theirs already).
  Future<bool> addEmail(
    String accessToken,
    String email,
    String password,
  ) async =>
      (await _call(
        'POST',
        'me/email',
        accessToken: accessToken,
        body: {'email': email, 'password': password},
        once: true,
      ))['sent'] ==
      true;

  /// Confirms the email [addEmail] sent [code] to: the player, with it.
  Future<Player> verifyEmail(String accessToken, String code) async => _player(
    await _call(
      'POST',
      'me/email/verify',
      accessToken: accessToken,
      body: {'code': code},
      once: true,
    ),
  );

  /// Sends a code to reset the password to [email], if a player of the
  /// game has it confirmed: the answer is the same either way.
  Future<void> forgotPassword(String email) =>
      _call('POST', 'password/forgot', body: {'email': email}, once: true);

  /// Sets [newPassword] with the [code] [forgotPassword] sent: every
  /// session of the player ends.
  Future<void> resetPassword(String email, String code, String newPassword) =>
      _call(
        'POST',
        'password/reset',
        body: {'email': email, 'code': code, 'newPassword': newPassword},
        once: true,
      );

  /// Adds a username and password to [accessToken]'s player: a
  /// [LinkedPlayer], as [linkGoogle].
  Future<Player> linkUsername(
    String accessToken,
    String username,
    String password,
  ) async => LinkedPlayer.fromJson(
    await _call(
      'POST',
      'link/username',
      accessToken: accessToken,
      body: {'username': username, 'password': password},
    ),
  );

  /// Changes the player's password. Their other sessions end: only
  /// [sessionToken]'s, if given, stays. Answers with the access token to use
  /// from now on (null from a server before 1.4.0): one from before can't add
  /// a way in or confirm an email any more.
  Future<({String accessToken, Duration expiresIn})?> changePassword(
    String accessToken,
    String password,
    String newPassword, {
    String? sessionToken,
  }) async {
    final json = await _call(
      'POST',
      'me/password',
      accessToken: accessToken,
      body: {
        'password': password,
        'newPassword': newPassword,
        'sessionToken': ?sessionToken,
      },
      once: true,
    );
    return switch (json) {
      {'accessToken': final String access, 'expiresIn': final num seconds}
          when access.isNotEmpty =>
        (accessToken: access, expiresIn: Duration(seconds: seconds.toInt())),
      _ => null,
    };
  }

  /// Where the file of [accessToken]'s player's data is up to.
  Future<DataExport> dataExport(String accessToken) async =>
      DataExport.fromJson(
        await _call('GET', 'me/export', accessToken: accessToken),
      );

  /// Has that file made, or answers with the one being made or made in the
  /// last 24 hours: asking twice makes one.
  Future<DataExport> requestDataExport(String accessToken) async =>
      DataExport.fromJson(
        await _call('POST', 'me/export', accessToken: accessToken),
      );

  /// Deletes the player, as [accessToken] says, or with no access token, as
  /// [sessionToken] (a live session of theirs) says. A session token works
  /// while the game has player accounts off, when no access token can be
  /// had.
  Future<void> deleteMe(String? accessToken, {String? sessionToken}) {
    if ((accessToken == null) == (sessionToken == null)) {
      throw ArgumentError('Give an access token or a session token.');
    }
    return _call(
      'DELETE',
      'me',
      accessToken: accessToken,
      body: sessionToken == null ? null : {'sessionToken': sessionToken},
    );
  }

  Future<SignedIn> _signIn(
    String path, [
    Map<String, Object?>? body,
    bool once = false,
  ]) async => SignedIn.fromJson(
    await _call('POST', path, body: body ?? const {}, once: once),
  );

  Player _player(Map<String, Object?> json) {
    final player = json['player'];
    if (player is! Map<String, Object?>) {
      throw const PlayersException(null, ['The server sent back no player.']);
    }
    return Player.fromJson(player);
  }

  /// [method] on `v1/{game}/{path}`: the answer's JSON object. Tried again
  /// when the service is busy, unless [once].
  Future<Map<String, Object?>> _call(
    String method,
    String path, {
    String? accessToken,
    Map<String, Object?>? body,
    bool once = false,
  }) async {
    for (var attempt = 1; ; attempt++) {
      final response = await _send(method, path, accessToken, body);
      final seconds = int.tryParse(response.headers['retry-after'] ?? '');
      // Only a busy table says when to try again: a 503 without it (Google
      // sign-in not set up) won't change.
      if (response.statusCode == 503 &&
          seconds != null &&
          !once &&
          attempt < tries) {
        await _wait(Duration(seconds: seconds.clamp(1, 5)) * attempt);
        continue;
      }
      return _answer(response);
    }
  }

  Future<http.Response> _send(
    String method,
    String path,
    String? accessToken,
    Map<String, Object?>? body,
  ) async {
    final request = http.Request(
      method,
      baseUrl.resolve('v1/${Uri.encodeComponent(game)}/$path'),
    )..headers.addAll(await keyHeaders(apiKey));
    if (accessToken != null) {
      request.headers['authorization'] = 'Bearer $accessToken';
    }
    if (body != null) {
      request.headers['content-type'] = 'application/json';
      request.body = jsonEncode(body);
    }
    try {
      return await http.Response.fromStream(
        await client.send(request).timeout(const Duration(seconds: 20)),
      );
    } on Exception {
      throw const PlayersException(null, [
        'Couldn’t reach Just Cloud Services. Check the connection and try again.',
      ]);
    }
  }

  static Map<String, Object?> _answer(http.Response response) {
    Object? json;
    try {
      json = jsonDecode(utf8.decode(response.bodyBytes));
    } on FormatException {
      json = null;
    }
    if (response.statusCode >= 200 && response.statusCode < 300) {
      if (json is Map<String, Object?>) return json;
      throw PlayersException(response.statusCode, const [
        'The server sent back an answer this game can’t read.',
      ]);
    }
    final map = json is Map<String, Object?> ? json : const <String, Object?>{};
    final errors = map['errors'];
    throw PlayersException(
      response.statusCode,
      errors is List && errors.isNotEmpty
          ? [for (final e in errors) '$e']
          : ['Just Cloud Services said ${response.statusCode}. Try again.'],
      code: codeOf(map),
    );
  }
}

/// A refusal's `code`, from its answer [json]: null when it has none.
String? codeOf(Map<String, Object?> json) =>
    json['code'] is String && (json['code'] as String).isNotEmpty
    ? json['code'] as String
    : null;
