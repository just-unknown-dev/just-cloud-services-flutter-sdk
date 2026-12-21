/// Player accounts: a game's players signed in to Just Cloud Services.
library;

import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;

import 'address.dart';
import 'apple/apple.dart';
import 'google/google.dart';
import 'options.dart';
import 'players_api.dart';
import 'session_store.dart';

/// Signs a game's players in to Just Cloud Services
/// (docs/design/player-accounts.md): anonymously, with Google or Apple, or
/// with a username and password, and an email for it. Each game has its own
/// players, and its developer turns each way in on in the dashboard
/// (Player accounts › Sign-in methods).
///
/// ```dart
/// JustCloud.initialize(DefaultJustCloudOptions.currentPlatform);
/// final auth = JustCloudAuth();
/// await auth.initialize();
/// final player = await auth.signIn(); // the kept player, or a new anonymous one
/// ```
///
/// The game's developer adds Player accounts to its project first, in the
/// dashboard. [signIn] resumes the player kept on this device, or makes an
/// anonymous one. The rest — Google, Apple, usernames and emails, linking,
/// deleting — are
/// methods of this class; they throw [PlayersException] with words a game
/// can show. The other classes (data, leaderboards, files and the rest)
/// take it, and call as its signed-in [player].
///
/// Just Game Engine games give it to just_game_services'
/// `JustCloudAuthProvider`, for the engine's `AuthManager`.
class JustCloudAuth {
  /// [game] is its name on Play (its subdomain). It, [apiUrl],
  /// [googleClientId], [appleServicesId] and [apiKey] default to
  /// `JustCloud.initialize`'s options, then to the `--dart-define`s
  /// (`JUST_CLOUD_PLAYERS_API`, `JUST_CLOUD_PLAYERS_GOOGLE_CLIENT_ID`,
  /// `JUST_CLOUD_APPLE_SERVICES_ID`, `JUST_CLOUD_API_KEY`); the options'
  /// key only for the options' game. Without a game either way,
  /// it throws a [StateError]. Sessions are kept in [sessions]: unless
  /// given, [defaultSessionStore]'s, encrypted on Android and iOS.
  JustCloudAuth({
    String? game,
    String? apiUrl,
    String? googleClientId,
    String? appleServicesId,
    String? apiKey,
    SessionStore? sessions,
    http.Client? client,
    GoogleSignIn? google,
    AppleSignIn? apple,
    DateTime Function()? now,
  }) : this._(
         gameOr(game, 'JustCloudAuth'),
         apiUrl: apiUrl,
         googleClientId: googleClientId,
         appleServicesId: appleServicesId,
         apiKey: apiKey,
         sessions: sessions,
         client: client,
         google: google,
         apple: apple,
         now: now,
       );

  JustCloudAuth._(
    this.game, {
    required String? apiUrl,
    required String? googleClientId,
    required String? appleServicesId,
    required String? apiKey,
    required SessionStore? sessions,
    required http.Client? client,
    required GoogleSignIn? google,
    required AppleSignIn? apple,
    required DateTime Function()? now,
  }) : apiUrl = apiUrl ?? defaultPlayersApi(),
       googleClientId = googleClientId ?? defaultGoogleClientId(),
       appleServicesId = appleServicesId ?? defaultAppleServicesId(),
       apiKey = apiKey == null
           ? defaultApiKey(game)
           : (apiKey.isEmpty ? null : apiKey),
       _sessions = sessions ?? defaultSessionStore(),
       _client = client,
       _ownsClient = client == null,
       _google = google,
       _apple = apple,
       _now = now ?? DateTime.now;

  final String game;
  final String apiUrl;
  final String googleClientId;

  /// The game's Apple Services ID, for Apple's page (the web, Android,
  /// Windows and Linux); empty for none. iOS and macOS sign in with the
  /// app's bundle ID instead.
  final String appleServicesId;

  /// The app's API key, which every call to the players API, and the data
  /// API's classes made with this provider, send; null for none. Not a
  /// secret: it ships in the game.
  final String? apiKey;
  final SessionStore _sessions;
  final bool _ownsClient;
  final DateTime Function() _now;
  http.Client? _client;
  GoogleSignIn? _google;
  AppleSignIn? _apple;

  /// The signed-in player, or null; listen to it to follow sign-ins and
  /// sign-outs.
  final ValueNotifier<Player?> player = ValueNotifier(null);

  /// On the web: why a Google sign-in that left the page for Google's didn't
  /// finish, when [initialize] took it back. The game shows it, then clears
  /// it.
  PlayersException? googleError;

  /// As [googleError], for an Apple sign-in that left the page for Apple's.
  PlayersException? appleError;

  String? _accessToken;
  DateTime? _accessExpires;
  Future<String>? _refreshing;

  String get _key => 'just_cloud.$game.session';

  PlayersApi get _api {
    if (apiUrl.isEmpty) {
      throw StateError(
        'The players API has no address: give JustCloudAuth an '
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

  AppleSignIn get _appleSignIn =>
      _apple ??= createAppleSignIn(game: game, servicesId: appleServicesId);

  // ── Signing in ─────────────────────────────────────────────────────────────

  /// On the web, finishes a Google or Apple sign-in or link that left the
  /// page for Google's or Apple's: the answer is in the address. Its
  /// problems go in [googleError] or [appleError]. Anywhere else, nothing to
  /// do until [signIn].
  Future<void> initialize() async {
    await _returnedGoogle();
    await _returnedApple();
  }

  Future<void> _returnedGoogle() async {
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

  Future<void> _returnedApple() async {
    final AppleAnswer? answer;
    try {
      answer = await _appleSignIn.returned();
    } on PlayersException catch (e) {
      appleError = e;
      return;
    }
    if (answer == null) return;
    try {
      await _finishApple(answer);
    } on PlayersException catch (e) {
      appleError = e;
    }
  }

  /// The player kept on this device, or a new anonymous one. When the kept
  /// session has ended, an anonymous player is replaced by a new one (theirs
  /// can't be reached any more); any other is a [PlayersException] (401), and
  /// the game asks them to sign in.
  Future<Player> signIn() async {
    if (player.value case final signedIn?) return signedIn;
    final kept = await _kept();
    if (kept != null) {
      try {
        await _signedIn(await _api.refresh(kept.token));
        return player.value!;
      } on PlayersException catch (e) {
        if (e.status != 401) rethrow;
        await _sessions.delete(_key);
        if (!kept.anonymous) rethrow;
      }
    }
    await _signedIn(await _api.anonymous());
    return player.value!;
  }

  /// Ends this device's session. An anonymous player can't come back.
  /// Never throws: the player is signed out here even when the players API
  /// can't be reached, or has no address, and the session runs out on its
  /// own.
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

  /// Whether a player is signed in: [player] has one.
  bool get isSignedIn => player.value != null;

  /// Lets go of the HTTP client it made; a client it was given stays open.
  Future<void> dispose() async {
    if (_ownsClient) {
      _client?.close();
      _client = null;
    }
  }

  // ── Other ways in, linking and deleting ────────────────────────────────────

  /// Signs in as a Google account's player in this game, or makes one. On
  /// Android, Google's own account sheet opens in the game; the game needs
  /// an Android OAuth client for its package and signing key, in the
  /// players' Google Cloud project. On iOS and desktops, Google's page opens
  /// in a browser. On the web the page leaves for Google's and this never
  /// completes: the game's next [initialize] finishes it. To keep an
  /// anonymous player's progress, [linkGoogle] instead.
  Future<Player> signInWithGoogle() async {
    final answer = await _googleSignIn.start(GoogleIntent.signIn);
    return _finishGoogle(answer);
  }

  /// Signs in as an Apple Account's player in this game, or makes one. On
  /// iOS and macOS, Apple's own sheet opens, for the app's bundle ID. On
  /// Android, Windows and Linux, Apple's page opens in a browser (in the
  /// game on Android), for the game's [appleServicesId]. On the web the page
  /// leaves for Apple's and this never completes: the game's next
  /// [initialize] finishes it. Only the account's ID is kept, never its
  /// email or name. To keep an anonymous player's progress, [linkApple]
  /// instead.
  Future<Player> signInWithApple() async =>
      _finishApple(await _appleSignIn.start(AppleIntent.signIn));

  /// A new player with a username (3–20 letters, digits, `_`, `.` or `-`)
  /// and a password (8–128 characters). A forgotten password loses the
  /// account, unless the player adds an email ([addEmail]), or links
  /// Google or Apple too.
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

  /// Adds the player's Apple Account, as [linkGoogle] adds Google's. A 409
  /// means that account already has a player in this game: the game may
  /// offer [signInWithApple].
  Future<Player> linkApple() async {
    await accessToken(); // signed in, before leaving for Apple
    return _finishApple(await _appleSignIn.start(AppleIntent.link));
  }

  /// Sends a 6-digit code to [email], for the signed-in player, who has a
  /// username. [verifyEmail] with the code adds it: they can then sign in
  /// with it ([signInWithEmail]), and reset a forgotten password
  /// ([requestPasswordReset]). [password] is theirs: an email can reset it,
  /// so the game asks for it again, as for [changePassword]; a wrong one is
  /// a 403. Codes last 15 minutes; an address gets 5 emails an hour and 10
  /// a day (a 429 with code `email-limit`). False when the email is theirs
  /// already, and none was sent.
  Future<bool> addEmail(String email, {required String password}) async =>
      _api.addEmail(await accessToken(), email, password);

  /// Adds the email [addEmail] sent [code] to; one it replaces is told. A
  /// wrong or old code is a [PlayersException] with code `code-wrong`, and
  /// after 5 tries so is the right one. A 409 means another player of the
  /// game has the email.
  Future<Player> verifyEmail(String code) async =>
      _updated(await _api.verifyEmail(await accessToken(), code));

  /// Signs in with a player's confirmed email and their password.
  Future<Player> signInWithEmail(String email, String password) async =>
      _switchTo(await _api.signInWithEmail(email, password));

  /// Sends a code to reset the password to [email], if a player of this
  /// game has it confirmed. It answers the same whether or not one does, so
  /// it can't tell anyone whose email is whose.
  Future<void> requestPasswordReset(String email) => _api.forgotPassword(email);

  /// Sets [newPassword] with the [code] [requestPasswordReset] sent. Every
  /// session of the player ends, on every device: they sign in again, with
  /// [signInWithEmail] or their username. A wrong code is a
  /// [PlayersException] with code `code-wrong`.
  Future<void> resetPassword(String email, String code, String newPassword) =>
      _api.resetPassword(email, code, newPassword);

  /// Adds a username and password to the signed-in player.
  Future<Player> linkUsername(String username, String password) async =>
      _linked(await _api.linkUsername(await accessToken(), username, password));

  /// Changes the player's password. Their other devices are signed out;
  /// this one stays signed in. Wrong current passwords count towards the
  /// same lock as signing in (a 429).
  Future<void> changePassword(String password, String newPassword) async {
    final access = await accessToken();
    final kept = await _kept();
    final token = await _api.changePassword(
      access,
      password,
      newPassword,
      sessionToken: kept?.token,
    );
    if (token != null) _useToken(token.accessToken, token.expiresIn);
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

  /// Has a file made of everything the game keeps about the player, for them
  /// to download ([DataExport]). The server makes it in the background,
  /// usually in under a minute: ask [dataExport] every few seconds until
  /// it's ready, then open its `url` in the browser. The file is kept 24
  /// hours, and asking again in that time answers with the same one. Throws
  /// [PlayersException]; a 429 with code `exports-daily-limit` means the
  /// game's players have asked for all it makes in a day. (Just Cloud
  /// Services 1.4.0.)
  Future<DataExport> requestDataExport() async =>
      _api.requestDataExport(await accessToken());

  /// Where the file of the player's data is up to, asked for by
  /// [requestDataExport] on any of their devices.
  Future<DataExport> dataExport() async => _api.dataExport(await accessToken());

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

  Future<Player> _finishApple(AppleAnswer answer) async {
    switch (answer.intent) {
      case AppleIntent.signIn:
        return _switchTo(
          await _api.apple(answer.idToken, answer.nonce, code: answer.code),
        );
      case AppleIntent.link:
        return _linked(
          await _api.linkApple(
            await accessToken(),
            answer.idToken,
            answer.nonce,
            code: answer.code,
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
    _useToken(s.accessToken, s.expiresIn);
    await _sessions.write(
      _key,
      jsonEncode({'token': s.sessionToken, 'anonymous': s.player.isAnonymous}),
    );
    player.value = s.player;
    return s.player;
  }

  /// [token] is the access token from now on. A minute's margin, so a call
  /// doesn't leave with one about to lapse.
  void _useToken(String token, Duration lasts) {
    _accessToken = token;
    _accessExpires = _now().add(lasts - const Duration(minutes: 1));
  }

  /// A link's answer: from a 1.2.0 server, with an access token that says
  /// the player has an account now, kept in place of the one before.
  Future<Player> _linked(Player p) async {
    if (p case LinkedPlayer(:final accessToken?, :final expiresIn?)) {
      _useToken(accessToken, expiresIn);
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
