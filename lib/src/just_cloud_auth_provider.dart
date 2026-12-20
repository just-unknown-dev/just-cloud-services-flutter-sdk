/// Player accounts for just_game_engine games, through the engine's
/// `AuthManager`.
library;

import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:just_game_services/just_game_services.dart';

import 'address.dart';
import 'google/google.dart';
import 'options.dart';
import 'players_api.dart';
import 'session_store.dart';

/// Signs a game's players in to Just Cloud Services
/// (docs/design/player-accounts.md): anonymously, with Google, or with a
/// username and password. Each game has its own players.
///
/// ```dart
/// JustCloud.initialize(DefaultJustCloudOptions.currentPlatform);
/// final players = JustCloudAuthProvider();
/// final engine = Engine(
///   config: EngineConfig(
///     services: [AuthManager()..registerProvider(players)],
///   ),
/// );
/// await engine.initialize();
/// final user = await engine.auth.signIn(); // the kept player, or a new anonymous one
/// ```
///
/// The game's developer adds Player accounts to its project first, in the
/// dashboard. [signIn] resumes the player kept on this device, or makes an
/// anonymous one. The rest — Google, usernames, linking, deleting — are
/// methods of this class; they throw [PlayersException] with words a game
/// can show.
class JustCloudAuthProvider implements AuthProvider {
  /// [game] is its name on Play (its subdomain). It, [apiUrl],
  /// [googleClientId] and [apiKey] default to `JustCloud.initialize`'s
  /// options, then to the `--dart-define`s (`JUST_CLOUD_PLAYERS_API`,
  /// `JUST_CLOUD_PLAYERS_GOOGLE_CLIENT_ID`, `JUST_CLOUD_API_KEY`); the
  /// options' key only for the options' game. Without a game either way,
  /// it throws a [StateError]. Sessions are kept in [sessions]: unless
  /// given, [defaultSessionStore]'s, encrypted on Android and iOS.
  JustCloudAuthProvider({
    String? game,
    String? apiUrl,
    String? googleClientId,
    String? apiKey,
    SessionStore? sessions,
    http.Client? client,
    GoogleSignIn? google,
    DateTime Function()? now,
  }) : this._(
         gameOr(game, 'JustCloudAuthProvider'),
         apiUrl: apiUrl,
         googleClientId: googleClientId,
         apiKey: apiKey,
         sessions: sessions,
         client: client,
         google: google,
         now: now,
       );

  JustCloudAuthProvider._(
    this.game, {
    required String? apiUrl,
    required String? googleClientId,
    required String? apiKey,
    required SessionStore? sessions,
    required http.Client? client,
    required GoogleSignIn? google,
    required DateTime Function()? now,
  }) : apiUrl = apiUrl ?? defaultPlayersApi(),
       googleClientId = googleClientId ?? defaultGoogleClientId(),
       apiKey = apiKey == null
           ? defaultApiKey(game)
           : (apiKey.isEmpty ? null : apiKey),
       _sessions = sessions ?? defaultSessionStore(),
       _client = client,
       _ownsClient = client == null,
       _google = google,
       _now = now ?? DateTime.now;

  final String game;
  final String apiUrl;
  final String googleClientId;

  /// The app's API key, which every call to the players API, and the data
  /// API's classes made with this provider, send; null for none. Not a
  /// secret: it ships in the game.
  final String? apiKey;
  final SessionStore _sessions;
  final bool _ownsClient;
  final DateTime Function() _now;
  http.Client? _client;
  GoogleSignIn? _google;

  /// The signed-in player, or null; listen to it to follow sign-ins and
  /// sign-outs.
  final ValueNotifier<Player?> player = ValueNotifier(null);

  /// On the web: why a Google sign-in that left the page for Google's didn't
  /// finish, when [initialize] took it back. The game shows it, then clears
  /// it.
  PlayersException? googleError;

  String? _accessToken;
  DateTime? _accessExpires;
  Future<String>? _refreshing;

  String get _key => 'just_cloud.$game.session';

  PlayersApi get _api {
    if (apiUrl.isEmpty) {
      throw StateError(
        'The players API has no address: give JustCloudAuthProvider an '
        'apiUrl, or build with --dart-define=JUST_CLOUD_PLAYERS_API=<url>.',
      );
    }
    return PlayersApi(
      baseUrl: apiAddress(apiUrl, 'The players API'),
      game: game,
      client: _client ??= http.Client(),
      apiKey: apiKey,
    );
  }

  GoogleSignIn get _googleSignIn =>
      _google ??= createGoogleSignIn(game: game, clientId: googleClientId);

  // ── AuthProvider ──────────────────────────────────────────────────────────

  /// On the web, finishes a Google sign-in or link that left the page for
  /// Google's: the answer is in the address. Its problems go in
  /// [googleError]. Anywhere else, nothing to do until [signIn].
  @override
  Future<void> initialize() async {
    final GoogleAnswer? answer;
    try {
      answer = await _googleSignIn.returned();
    } on PlayersException catch (e) {
      googleError = e;
      return;
    }
    if (answer == null) return;
    try {
      await _finishGoogle(answer);
    } on PlayersException catch (e) {
      googleError = e;
    }
  }

  /// The player kept on this device, or a new anonymous one. When the kept
  /// session has ended, an anonymous player is replaced by a new one (theirs
  /// can't be reached any more); any other is a [PlayersException] (401), and
  /// the game asks them to sign in.
  @override
  Future<AuthUser?> signIn() async {
    if (player.value != null) return currentUser;
    final kept = await _kept();
    if (kept != null) {
      try {
        await _signedIn(await _api.refresh(kept.token));
        return currentUser;
      } on PlayersException catch (e) {
        if (e.status != 401) rethrow;
        await _sessions.delete(_key);
        if (!kept.anonymous) rethrow;
      }
    }
    await _signedIn(await _api.anonymous());
    return currentUser;
  }

  /// Ends this device's session. An anonymous player can't come back.
  /// Never throws: the player is signed out here even when the players API
  /// can't be reached, or has no address, and the session runs out on its
  /// own.
  @override
  Future<void> signOut() async {
    final kept = await _kept();
    _forget();
    await _sessions.delete(_key);
    if (kept != null && apiUrl.isNotEmpty) {
      try {
        await _api.signOut(kept.token);
      } on PlayersException {
        // Signed out here either way; the session runs out on its own.
      }
    }
  }

  @override
  bool get isSignedIn => player.value != null;

  /// [AuthUser.uid] is the player ID; [AuthUser.displayName] "Player" and
  /// the first 6 characters of the ID in capitals ("Player ABC234"), the
  /// name leaderboards show until the player chooses one. Never their
  /// username, which is half of how they sign in: for the name they chose,
  /// read [JustCloudNames.name].
  @override
  AuthUser? get currentUser {
    final p = player.value;
    if (p == null) return null;
    return AuthUser(
      uid: p.id,
      // The data API's default name (its names.ts, defaultName).
      displayName: 'Player ${p.id.substring(0, 6).toUpperCase()}',
      platform: AuthPlatform.none,
    );
  }

  @override
  Future<void> dispose() async {
    if (_ownsClient) {
      _client?.close();
      _client = null;
    }
  }

  // ── Beyond AuthProvider ───────────────────────────────────────────────────

  /// Signs in as a Google account's player in this game, or makes one. On
  /// the web the page leaves for Google's and this never completes: the
  /// game's next [initialize] finishes it. To keep an anonymous player's
  /// progress, [linkGoogle] instead.
  Future<Player> signInWithGoogle() async {
    final answer = await _googleSignIn.start(GoogleIntent.signIn);
    return _finishGoogle(answer);
  }

  /// A new player with a username (3–20 letters, digits, `_`, `.` or `-`)
  /// and a password (8–128 characters). There's no email: a forgotten
  /// password loses the account, unless Google is linked too.
  Future<Player> signUpWithUsername(String username, String password) async =>
      _switchTo(await _api.signUpWithUsername(username, password));

  Future<Player> signInWithUsername(String username, String password) async =>
      _switchTo(await _api.signInWithUsername(username, password));

  /// Adds the player's Google account, so they can sign in with it on any
  /// device. Their ID and progress stay. A 409 means that account already
  /// has a player in this game: the game may offer [signInWithGoogle]. On
  /// the web, as for [signInWithGoogle], [initialize] finishes it.
  Future<Player> linkGoogle() async {
    await accessToken(); // signed in, before leaving for Google
    final answer = await _googleSignIn.start(GoogleIntent.link);
    return _finishGoogle(answer);
  }

  /// Adds a username and password to the signed-in player.
  Future<Player> linkUsername(String username, String password) async =>
      _linked(await _api.linkUsername(await accessToken(), username, password));

  /// Changes the player's password. Their other devices are signed out;
  /// this one stays signed in. Wrong current passwords count towards the
  /// same lock as signing in (a 429).
  Future<void> changePassword(String password, String newPassword) async {
    final access = await accessToken();
    final kept = await _kept();
    await _api.changePassword(
      access,
      password,
      newPassword,
      sessionToken: kept?.token,
    );
  }

  /// Signs the player out on every device, this one too: for a lost phone,
  /// or a password someone else may know. Throws [PlayersException] if the
  /// players API couldn't be reached (or [StateError] if it has no
  /// address), and stays signed in here.
  Future<void> signOutEverywhere() async {
    final kept = await _kept();
    if (kept != null) await _api.signOut(kept.token, everywhere: true);
    _forget();
    await _sessions.delete(_key);
  }

  /// Deletes the player, their ways of signing in and their sessions, for
  /// good, with their cloud data, scores and files. (Stores require games
  /// with accounts to offer this.) It goes with the session kept on this
  /// device, so it works with no access token, while the game has player
  /// accounts off, and without an API key the game takes. If it's cut
  /// short, a [PlayersException] with status 503 says so: the player is
  /// still signed in, and calling it again finishes. A session that has
  /// ended is a 401, and the player is signed out here: they sign in again
  /// to delete it.
  Future<void> deleteAccount() async {
    final kept = await _kept();
    if (kept == null) {
      await _api.deleteMe(await accessToken());
    } else {
      try {
        await _api.deleteMe(null, sessionToken: kept.token);
      } on PlayersException catch (e) {
        if (e.status == 401) {
          _forget();
          await _sessions.delete(_key);
        }
        rethrow;
      }
    }
    _forget();
    await _sessions.delete(_key);
  }

  /// The player's latest details from the server.
  Future<Player> refreshPlayer() async =>
      _updated(await _api.me(await accessToken()));

  /// An access token for the other services (cloud data, leaderboards): an
  /// hour's proof of who the player is, renewed when it's nearly out. With
  /// [renew], a new one even so: for a token a service has just refused.
  Future<String> accessToken({bool renew = false}) {
    final token = _accessToken;
    final expires = _accessExpires;
    if (!renew &&
        token != null &&
        expires != null &&
        _now().isBefore(expires)) {
      return Future.value(token);
    }
    return _refreshing ??= _refresh().whenComplete(() => _refreshing = null);
  }

  // ── Inside ────────────────────────────────────────────────────────────────

  Future<String> _refresh() async {
    final kept = await _kept();
    if (kept == null) {
      throw const PlayersException(401, ['Sign in first.']);
    }
    try {
      await _signedIn(await _api.refresh(kept.token));
    } on PlayersException catch (e) {
      if (e.status == 401) {
        _forget();
        await _sessions.delete(_key);
      }
      rethrow;
    }
    return _accessToken!;
  }

  Future<Player> _finishGoogle(GoogleAnswer answer) async {
    switch (answer.intent) {
      case GoogleIntent.signIn:
        return _switchTo(await _api.google(answer.idToken, answer.nonce));
      case GoogleIntent.link:
        return _linked(
          await _api.linkGoogle(
            await accessToken(),
            answer.idToken,
            answer.nonce,
          ),
        );
    }
  }

  /// Signed in as another player: this device's old session ends.
  Future<Player> _switchTo(SignedIn signedIn) async {
    final old = await _kept();
    final p = await _signedIn(signedIn);
    if (old != null && old.token != signedIn.sessionToken) {
      try {
        await _api.signOut(old.token);
      } on PlayersException {
        // The new player is signed in either way; the old session runs out.
      }
    }
    return p;
  }

  Future<Player> _signedIn(SignedIn s) async {
    _accessToken = s.accessToken;
    // A minute's margin, so a call doesn't leave with a token about to lapse.
    _accessExpires = _now().add(s.expiresIn - const Duration(minutes: 1));
    await _sessions.write(
      _key,
      jsonEncode({'token': s.sessionToken, 'anonymous': s.player.isAnonymous}),
    );
    player.value = s.player;
    return s.player;
  }

  /// A link's answer: from a 1.2.0 server, with an access token that says
  /// the player has an account now, kept in place of the one before.
  Future<Player> _linked(Player p) async {
    if (p case LinkedPlayer(:final accessToken?, :final expiresIn?)) {
      _accessToken = accessToken;
      _accessExpires = _now().add(expiresIn - const Duration(minutes: 1));
    }
    return _updated(p is LinkedPlayer ? p.player : p);
  }

  Future<Player> _updated(Player p) async {
    player.value = p;
    final kept = await _kept();
    if (kept != null && kept.anonymous != p.isAnonymous) {
      await _sessions.write(
        _key,
        jsonEncode({'token': kept.token, 'anonymous': p.isAnonymous}),
      );
    }
    return p;
  }

  void _forget() {
    _accessToken = null;
    _accessExpires = null;
    player.value = null;
  }

  Future<({String token, bool anonymous})?> _kept() async {
    final text = await _sessions.read(_key);
    if (text == null) return null;
    try {
      final json = jsonDecode(text) as Map<String, Object?>;
      return (
        token: json['token'] as String,
        anonymous: json['anonymous'] as bool? ?? true,
      );
    } on Object {
      await _sessions.delete(_key);
      return null;
    }
  }
}
