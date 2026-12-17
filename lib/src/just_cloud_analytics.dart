/// Custom events and sessions (docs/design/storage-analytics.md, "Custom
/// events" and "Sessions").
library;

import 'dart:async';
import 'dart:convert';

import 'package:flutter/widgets.dart';
import 'package:http/http.dart' as http;
import 'package:just_game_engine/just_game_engine.dart';

import 'data_api.dart';
import 'just_cloud_auth_provider.dart';
import 'players_api.dart';
import 'session_store.dart';

/// An event waiting to be sent, as it's sent: `{name, at, params?}`.
final class _Event {
  _Event(this.json) : size = utf8.encode(jsonEncode(json)).length;

  final Map<String, Object?> json;

  /// Its bytes as JSON, for keeping a request within 32 KB.
  final int size;
}

/// Sends a game's custom events to its Analytics, where the dashboard
/// counts them by day, and by each parameter's values. It sends sessions by
/// itself: `session_start` when the game starts (or comes back after 30
/// minutes in the background) and `session_end` with `seconds` when it goes
/// to the background or stops, so the dashboard can show sessions a day
/// and their average length. List it in the engine's services:
///
/// ```dart
/// final analytics = JustCloudAnalytics(players);
/// final engine = Engine(
///   config: EngineConfig(
///     services: [AuthManager()..registerProvider(players), analytics],
///   ),
/// );
/// await engine.initialize();
/// analytics.logEvent('level_complete', {'level': 3, 'stars': 2});
/// ```
///
/// Or, without an engine, call [start] and [stop] yourself.
///
/// **Never put personal data in an event's parameters**: no names, emails,
/// usernames, player IDs, addresses or free text a player typed. The
/// dashboard keeps each parameter's values as counts by value, so a
/// player's name sent as a value would be kept, by name. Use values from a
/// small, fixed set (a level, a weapon, a choice), numbers and booleans.
///
/// Events are queued and sent up to 100 (and 32 KB) a request: every
/// [flushEvery], once 50 are waiting, when the game goes to the background,
/// and on [flush]. The queue is kept on the device (up to [maxQueued]
/// events, the oldest dropped first), so events that weren't sent go with
/// the next start. They're sent only while a player is signed in: the game
/// needs Analytics and Player accounts. The events carry no player ID past
/// the data API, and the counts have none.
///
/// An event counts on the day (UTC) it was logged if that's today or
/// yesterday when it's sent; otherwise on the day it's sent. So events kept
/// on the device for more than a day count on the day they go.
///
/// If the data API says Analytics is off for the game (403), it stops for
/// the rest of the run: it sends nothing more and drops new events, keeping
/// those already queued for the next start. If it refuses the build's API
/// key (403, `api-key-invalid`), it sends nothing more this run either, but
/// keeps queueing new events, for a start that can send them. When a day's
/// limit is reached (429: the player's or the network's events today, or the
/// game's events for a day), it keeps the queue and sends nothing more until
/// the next UTC day. After any other 429 it waits a minute before sending
/// again, then twice as long each time it's refused, up to half an hour.
///
/// Counts are approximate. Besides the server's own retries, every copy of
/// the game on one device shares one kept queue (`just_cloud.{game}.events`
/// in the store): two tabs of a web game each save their own queue over
/// the other's, so an event can be sent twice or never.
class JustCloudAnalytics implements EngineService {
  /// [apiUrl] defaults to `JustCloud.initialize`'s options, then
  /// `JUST_CLOUD_DATA_API`. The queue is kept in [store]
  /// (`shared_preferences` unless given). It follows the app's
  /// lifecycle for sessions and for sending when the game goes to the
  /// background.
  JustCloudAnalytics(
    JustCloudAuthProvider auth, {
    String? apiUrl,
    http.Client? client,
    SessionStore? store,
    this.flushEvery = const Duration(seconds: 60),
  }) : _api = DataApi(auth, apiUrl: apiUrl, client: client),
       _store = store ?? SharedPreferencesSessionStore(),
       _followsApp = true,
       _lifecycle = null,
       _now = DateTime.now;

  /// For tests: calls through [api], follows [lifecycle] (nothing, unless
  /// given) instead of the app's, and tells the time with [now].
  JustCloudAnalytics.using(
    DataApi api, {
    required SessionStore store,
    Stream<AppLifecycleState>? lifecycle,
    DateTime Function()? now,
    this.flushEvery = const Duration(seconds: 60),
  }) : _api = api,
       _store = store,
       _followsApp = false,
       _lifecycle = lifecycle,
       _now = now ?? DateTime.now;

  /// The most events in one request.
  static const maxBatch = 100;

  /// The most bytes in one request, as JSON.
  static const maxRequestBytes = 32 * 1024;

  /// How many events waiting start a send.
  static const sendAt = 50;

  /// The most events kept waiting; past it, the oldest are dropped.
  static const maxQueued = 1000;

  /// The most parameters an event has.
  static const maxParams = 10;

  /// The longest string value, in characters.
  static const maxStringLength = 100;

  /// How long in the background starts a new session.
  static const newSessionAfter = Duration(minutes: 30);

  /// How long it waits after the first 429; twice as long after each
  /// next, up to [maxBackoff].
  static const firstBackoff = Duration(minutes: 1);

  /// The longest it waits after a 429.
  static const maxBackoff = Duration(minutes: 30);

  /// The event it sends when a session starts.
  static const sessionStart = 'session_start';

  /// The event it sends when the game goes to the background or stops,
  /// with `seconds`: its time in the foreground since the session started
  /// or last came back.
  static const sessionEnd = 'session_end';

  /// How often it sends what's waiting.
  final Duration flushEvery;

  /// Why the last send failed; null once one works. Its messages are the
  /// data API's, for the game's developer, not its players.
  final ValueNotifier<PlayersException?> error = ValueNotifier(null);

  final DataApi _api;
  final SessionStore _store;
  final bool _followsApp;
  final Stream<AppLifecycleState>? _lifecycle;
  final DateTime Function() _now;

  final _queue = <_Event>[];
  Future<void>? _loading;
  Future<void>? _flushing;
  Future<void>? _saving;
  var _dirty = false;
  var _started = false;
  var _stopped = false;
  var _dropping = false;
  Duration? _backoff;
  DateTime? _retryAt;
  DateTime? _foregroundSince;
  DateTime? _backgroundSince;
  Timer? _timer;
  AppLifecycleListener? _listener;
  StreamSubscription<AppLifecycleState>? _subscription;

  static final _name = RegExp(r'^[a-z][a-z0-9_]{0,39}$');

  /// What the server refuses in a string value: control characters (C0 and
  /// DEL), and halves of a surrogate pair standing alone.
  static final _unclean = RegExp(
    r'[\u0000-\u001F\u007F]|[\uD800-\uDBFF](?![\uDC00-\uDFFF])|'
    r'(?<![\uD800-\uDBFF])[\uDC00-\uDFFF]',
  );

  /// The data API's code for a day's events at a limit: the player's, the
  /// network's or the game's. They count again the next UTC day.
  static const _dailyLimitCode = 'events-daily-limit';

  /// The words of that refusal, for an answer without its code.
  static const _dailyLimit = 'as many events as it may';

  /// The players and data APIs' code for a call without an API key the game
  /// takes.
  static const _apiKeyInvalidCode = 'api-key-invalid';

  /// The player accounts it sends as.
  JustCloudAuthProvider get auth => _api.auth;

  /// How many events are waiting to be sent.
  int get queued => _queue.length;

  /// Whether it has stopped sending for the rest of the run, because the
  /// data API said Analytics (or Player accounts) is off for the game, or
  /// refused the build's API key.
  bool get stopped => _stopped;

  /// When it will send again after a 429; null when it isn't waiting.
  DateTime? get retryAt => _retryAt;

  String get _key => 'just_cloud.${auth.game}.events';

  // ── EngineService ─────────────────────────────────────────────────────────

  /// Starts a session: queues `session_start` after the events the last run
  /// didn't send, and starts sending every [flushEvery] and following the
  /// app's lifecycle. Called by the engine; without one, call it once with
  /// no [context].
  @override
  Future<void> start([ServiceContext? context]) async {
    if (_started) return;
    _started = true;
    _foregroundSince = _now();
    _log(sessionStart, const {});
    _timer = Timer.periodic(flushEvery, (_) => unawaited(flush()));
    if (_followsApp) {
      _listener = AppLifecycleListener(onStateChange: _lifecycleChanged);
    } else {
      _subscription = _lifecycle?.listen(_lifecycleChanged);
    }
    await _ready();
  }

  /// Ends the session (`session_end`), sends what's waiting, and keeps the
  /// rest for the next start. Called by the engine. It always finishes:
  /// saving the queue and letting go of the HTTP client happen whatever
  /// sending did.
  @override
  Future<void> stop() async {
    if (!_started) return;
    _started = false;
    _timer?.cancel();
    _timer = null;
    _listener?.dispose();
    _listener = null;
    final subscription = _subscription;
    _subscription = null;
    try {
      await subscription?.cancel();
      _toBackground(send: false);
      await flush();
    } finally {
      try {
        await _saving;
      } finally {
        _api.close();
      }
    }
  }

  // ── Calls ─────────────────────────────────────────────────────────────────

  /// Queues the event [name] with [params], to be sent soon.
  ///
  /// [name] and each parameter's name are 1 to 40 lowercase letters, digits
  /// and `_`, starting with a letter. There are up to 10 [params]; each
  /// value is a string, a finite number or a bool (counted as "true" and
  /// "false"). A string is up to 100 characters (code points), with no
  /// control characters (line breaks and tabs included) and no half of a
  /// character (a lone surrogate). `session_start` and `session_end` are
  /// sent by the client itself. A [DataException] (400) says what's wrong
  /// with an event that breaks these rules, as the server would; it isn't
  /// queued, so it can't cost the rest of a request.
  ///
  /// Values are kept as counts by value: never send personal data (names,
  /// emails, player IDs, free text) as a value.
  void logEvent(String name, [Map<String, Object> params = const {}]) {
    if (name == sessionStart || name == sessionEnd) {
      throw DataException(400, ['$name is sent by JustCloudAnalytics itself.']);
    }
    final problem = _problem(name, params);
    if (problem != null) throw DataException(400, [problem]);
    _log(name, params);
  }

  /// Sends the events waiting now, up to 100 a request, until none are
  /// left. It sends nothing when no player is signed in, after it has
  /// stopped, or while it waits after a 429. It never throws: a failure is
  /// in [error], and the events stay queued (except those the server
  /// refused as bad, 400 or 413, which are dropped).
  Future<void> flush() =>
      _flushing ??= _send().whenComplete(() => _flushing = null);

  // ── Inside ────────────────────────────────────────────────────────────────

  bool get _canSend {
    final retryAt = _retryAt;
    return !_stopped &&
        auth.isSignedIn &&
        (retryAt == null || !_now().isBefore(retryAt));
  }

  void _log(String name, Map<String, Object?> params) {
    if (_dropping) return;
    _queue.add(
      _Event({
        'name': name,
        'at': _stamp(_now()),
        if (params.isNotEmpty) 'params': Map.of(params),
      }),
    );
    if (_queue.length > maxQueued) {
      _queue.removeRange(0, _queue.length - maxQueued);
    }
    _persist();
    if (_queue.length >= sendAt) unawaited(flush());
  }

  Future<void> _send() async {
    await _ready();
    while (_queue.isNotEmpty && _canSend) {
      final batch = _batch();
      try {
        await _api.call(
          'POST',
          'events',
          body: {
            'events': [for (final event in batch) event.json],
          },
        );
      } on PlayersException catch (e) {
        _failed(e, batch);
        return;
      } on StateError catch (e) {
        // No data API (or players API) address: nothing can be sent this
        // run.
        _stopped = _dropping = true;
        _timer?.cancel();
        debugPrint('JustCloudAnalytics: ${e.message}');
        return;
      } on Object {
        // Anything else (the session store failing while the token renews,
        // say): the batch is kept for the next try. flush() never throws.
        error.value = const DataException(null, [
          'The events couldn’t be sent; they’ll be tried again.',
        ]);
        debugPrint('JustCloudAnalytics: events not sent.');
        return;
      }
      _queue.removeWhere(batch.contains);
      _backoff = null;
      _retryAt = null;
      error.value = null;
      _persist();
    }
  }

  /// The events to send next: the oldest, up to [maxBatch] and
  /// [maxRequestBytes] as `{"events":[…]}`.
  Set<_Event> _batch() {
    final batch = Set<_Event>.identity();
    var bytes = '{"events":[]}'.length;
    for (final event in _queue) {
      if (batch.length == maxBatch) break;
      final more = event.size + (batch.isEmpty ? 0 : 1);
      if (batch.isNotEmpty && bytes + more > maxRequestBytes) break;
      batch.add(event);
      bytes += more;
    }
    return batch;
  }

  void _failed(PlayersException e, Set<_Event> batch) {
    error.value = e;
    debugPrint('JustCloudAnalytics: events not sent (${e.status}).');
    switch (e.status) {
      case 403 when e.code == _apiKeyInvalidCode:
        // The build has no key the game takes: nothing goes this run. A
        // build with the right key, or the game no longer requiring keys,
        // can send the queue on a later start.
        _stopped = true;
        _timer?.cancel();
      case 403 || 404:
        // Analytics (or Player accounts) is off, or the data API has no
        // events: not this run.
        _stopped = _dropping = true;
        _timer?.cancel();
      case 429
          when e.code == _dailyLimitCode ||
              e.errors.any((m) => m.contains(_dailyLimit)):
        // A day's limit (the player's, the network's or the game's): nothing
        // more counts until the next UTC day, so nothing goes until then.
        final now = _now().toUtc();
        _backoff = null;
        _retryAt = DateTime.utc(now.year, now.month, now.day + 1);
      case 429:
        final last = _backoff;
        final next = last == null ? firstBackoff : last * 2;
        _backoff = next > maxBackoff ? maxBackoff : next;
        _retryAt = _now().add(_backoff!);
      case 400 || 413:
        // Refused as bad: sending them again would be refused again.
        _queue.removeWhere(batch.contains);
        _persist();
      default:
      // Unreachable, busy or signed out: kept for the next try.
    }
  }

  void _lifecycleChanged(AppLifecycleState state) {
    switch (state) {
      case AppLifecycleState.resumed:
        _toForeground();
      case AppLifecycleState.hidden ||
          AppLifecycleState.paused ||
          AppLifecycleState.detached:
        _toBackground();
      case AppLifecycleState.inactive:
      // Still in sight: a dialog, or another window in front.
    }
  }

  void _toForeground() {
    if (_foregroundSince != null) return;
    final now = _now();
    final away = _backgroundSince;
    _foregroundSince = now;
    _backgroundSince = null;
    if (away != null && now.difference(away) >= newSessionAfter) {
      _log(sessionStart, const {});
    }
  }

  void _toBackground({bool send = true}) {
    final since = _foregroundSince;
    if (since == null) return;
    final now = _now();
    _foregroundSince = null;
    _backgroundSince = now;
    final seconds = (now.difference(since).inMilliseconds / 1000).round();
    _log(sessionEnd, {'seconds': seconds < 0 ? 0 : seconds});
    if (send) unawaited(flush());
  }

  /// Loads the queue the last run kept, once, before what this run queued.
  Future<void> _ready() => _loading ??= _load();

  Future<void> _load() async {
    final List<_Event> kept;
    try {
      final text = await _store.read(_key);
      if (text == null) return;
      final json = jsonDecode(text);
      kept = [
        if (json is List)
          for (final item in json)
            if (_keepable(item)) _Event(item as Map<String, Object?>),
      ];
    } on Object {
      // Unreadable: as if nothing were kept.
      debugPrint('JustCloudAnalytics: the kept events couldn’t be read.');
      return;
    }
    _queue.insertAll(0, kept);
    if (_queue.length > maxQueued) {
      _queue.removeRange(0, _queue.length - maxQueued);
    }
  }

  /// Whether [item] is an event this client queued, still within the rules.
  static bool _keepable(Object? item) {
    if (item is! Map<String, Object?>) return false;
    final name = item['name'];
    final params = item['params'] ?? const <String, Object?>{};
    return name is String &&
        item['at'] is String &&
        params is Map<String, Object?> &&
        _problem(name, params) == null;
  }

  /// Saves the queue soon; saves made meanwhile are one.
  void _persist() {
    _dirty = true;
    _saving ??= _write();
  }

  Future<void> _write() async {
    try {
      await _ready();
      while (_dirty) {
        _dirty = false;
        if (_queue.isEmpty) {
          await _store.delete(_key);
        } else {
          await _store.write(
            _key,
            jsonEncode([for (final event in _queue) event.json]),
          );
        }
      }
    } on Object {
      debugPrint('JustCloudAnalytics: the queue couldn’t be kept.');
    } finally {
      _saving = null;
    }
  }

  /// What's wrong with the event [name] with [params] by the server's
  /// rules; null for nothing. Values aren't repeated: they could be what
  /// mustn't be sent.
  static String? _problem(String name, Map<String, Object?> params) {
    if (!_name.hasMatch(name)) {
      return '"$name" isn’t an event name: 1 to 40 lowercase letters, '
          'digits and "_", starting with a letter.';
    }
    if (params.length > maxParams) {
      return '$name: an event has at most $maxParams parameters.';
    }
    for (final MapEntry(:key, :value) in params.entries) {
      if (!_name.hasMatch(key)) {
        return '$name: "$key" isn’t a parameter name: 1 to 40 lowercase '
            'letters, digits and "_", starting with a letter.';
      }
      switch (value) {
        case String() when value.runes.length > maxStringLength:
          return '$name: $key is longer than $maxStringLength characters.';
        case String() when _unclean.hasMatch(value):
          return '$name: $key has a control character, or half of a '
              'character.';
        case num() when !value.isFinite:
          return '$name: $key isn’t a finite number.';
        case String() || num() || bool():
          break;
        default:
          return '$name: $key is a string, a number or a bool.';
      }
    }
    return null;
  }

  /// [time] in UTC, to the millisecond: `2026-12-15T10:00:00.000Z`.
  static String _stamp(DateTime time) => DateTime.fromMillisecondsSinceEpoch(
    time.millisecondsSinceEpoch,
    isUtc: true,
  ).toIso8601String();
}
